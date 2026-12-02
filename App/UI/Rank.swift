import SwiftUI
import TrackCore

/// Rank (the PWA's): each muscle ranked from its best lift relative to bodyweight, the overall rank (the average place
/// on the ladder) and the closest win. Asks for bodyweight first; the bodyweight button changes it.
struct RankScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.tabTraining) private var training
    @State private var opened: Muscle?

    var body: some View {
        let unit = training.settings.unit
        let bodyweight = training.settings.bodyweight
        TabPage {
            TabHead(title: "Rank") {
                if let bodyweight {
                    if model.ranks(of: training.sessions, bodyweight: bodyweight, choices: training.settings.lifts ?? [:]).contains(where: { $0.best != nil }) {
                        RoundButton(icon: .upload, label: "Share your rank") { model.present(RankShare(muscle: nil), tall: true) }
                    }
                    let text = "\(TrainingSet.display(kg: bodyweight, unit: unit)) \(unit.rawValue)"
                    Button(text) {
                        model.present(SheetFrame(title: "Bodyweight") { BodyweightForm(closes: true, settings: model.training.settings).padding(.top, Space.s3) })
                    }
                    .buttonStyle(SecondaryStyle(hug: true)).monospacedDigit()
                    .accessibilityLabel("Bodyweight \(text), edit")
                }
            }
            if let bodyweight {
                let choices = training.settings.lifts ?? [:]
                let ranks = model.ranks(of: training.sessions, bodyweight: bodyweight, choices: choices)
                let counted = model.derived("counted", of: training.sessions, at: AppModel.signature(choices)) { $0.countedNames(choices: choices) }
                // Apart only when it needs you: names Track doesn't know, and ones you chose not to count.
                let uncounted = counted.filter { $0.groups.isEmpty && (!$0.known || $0.chosen) }
                OverallCard(ranks: ranks, unit: unit).padding(.top, Space.s4)
                Text("Muscles").type(.t20).foregroundStyle(Palette.text).padding(.top, Space.s6).accessibilityAddTraits(.isHeader)
                VStack(spacing: Space.s3) {
                    ForEach(ranks, id: \.muscle) { rank in
                        MuscleRow(rank: rank, unit: unit, names: counted.filter { $0.groups.contains(rank.muscle.rawValue) }, opened: $opened)
                    }
                }
                .padding(.top, Space.s2)
                if !uncounted.isEmpty {
                    Chips(label: "Not counted", rows: uncounted).pad().frame(maxWidth: .infinity, alignment: .leading).raised().padding(.top, Space.s3)
                }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Icon.rank.image().foregroundStyle(Palette.accent)
                        .frame(width: Size.tile, height: Size.tile).raised(.control, .inner).accessibilityHidden(true)
                    Text("Unlock your ranks").type(.t20).foregroundStyle(Palette.text).padding(.top, Space.s3)
                    Text("Ranks compare your best lifts with your bodyweight.").type(.t14).foregroundStyle(Palette.muted)
                    BodyweightForm(closes: false, settings: model.training.settings).padding(.top, Space.s4)
                }
                .pad()
                .frame(maxWidth: .infinity, alignment: .leading)
                .raised()
                .padding(.top, Space.s4)
            }
        }
    }
}

/// The overall rank: the emblem in its colour beside the rank and how far to the next, the ladder of five bars, and
/// the closest win with the lift that gets it.
private struct OverallCard: View {
    let ranks: [MuscleRank]
    let unit: TrackCore.Settings.Unit

    var body: some View {
        let ranked = ranks.filter { $0.best != nil }
        let (overall, part) = overallRank(ranks)
        VStack(alignment: .leading, spacing: 0) {
            Text("Overall").type(.t14).foregroundStyle(Palette.muted)
            if ranked.isEmpty {
                Text("Unranked").type(.t20).foregroundStyle(Palette.text)
                Text("Log a lift to get ranked").type(.t14).foregroundStyle(Palette.muted)
            } else {
                Text(Ranks.names[overall]).type(.t28).foregroundStyle(Palette.ranks[overall])
                Text(toGo(overall, part)).type(.t14).foregroundStyle(Palette.muted)
            }
            // The ladder: full below your rank, filling through yours (the top rank is full), empty above.
            HStack(spacing: Space.s1) {
                ForEach(Ranks.names.indices, id: \.self) { index in
                    Bar(value: ranked.isEmpty || index > overall ? 0 : index < overall ? 1 : part, color: Palette.ranks[index])
                }
            }
            .padding(.top, Space.s4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(ranked.isEmpty ? "No ranked lifts yet" : "\(Ranks.names[overall]), \(Int((part * 100).rounded()))% to the next rank")
            HStack(spacing: Space.s1) {
                ForEach(Ranks.names.indices, id: \.self) { index in
                    Text(Ranks.names[index]).type(.t12).lineLimit(1).minimumScaleFactor(Shrink.label)
                        .foregroundStyle(!ranked.isEmpty && index == overall ? Palette.ranks[index] : Palette.muted)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, Space.s2)
            .accessibilityHidden(true)
            if let win = ranked.filter({ $0.next != nil }).max(by: { $0.progress < $1.progress }), let next = win.next, let best = win.best {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Closest win: \(win.muscle.rawValue) to \(Ranks.names[win.rank + 1])").type(.t14).foregroundStyle(Palette.muted)
                    Text("\(liftWeight(next.kg, best.kind, unit, target: true)) × \(next.reps) on \(best.exercise)").type(.t16).foregroundStyle(Palette.text)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, Space.s3)
                .overlay(alignment: .top) { Palette.line.frame(height: Size.hairline) }
                .padding(.top, Space.s3)
            }
        }
        .pad()
        .frame(maxWidth: .infinity, alignment: .leading)
        .raised()
    }
}

/// Overall: the average place on the ladder across muscles with a ranked lift, as the rank and the part of it reached.
private func overallRank(_ ranks: [MuscleRank]) -> (rank: Int, part: Double) {
    let ranked = ranks.filter { $0.best != nil }, top = Ranks.names.count - 1
    let score = ranked.isEmpty ? 0 : ranked.reduce(0) { $0 + min(Double(top), Double($1.rank) + $1.progress) } / Double(ranked.count)
    let overall = min(top, Int(score))
    return (overall, overall == top ? 1 : score - Double(overall))
}

/// The picture to share, as V1's rank card: the rank in its colour with how far the next is, then the ladder and each
/// muscle's best lift, highest first, then the muscles not ranked yet; or one muscle's best, what its next rank needs
/// and each lift counting there with the rank it reaches alone. The bodyweight shows only when asked.
private struct RankShare: View {
    @Environment(AppModel.self) private var model
    let muscle: Muscle?
    @State private var showWeight = false

    var body: some View {
        let training = model.training, unit = training.settings.unit, choices = training.settings.lifts ?? [:]
        let bodyweight = training.settings.bodyweight ?? 0
        let ranks = training.sessions.muscleRanks(bodyweight: bodyweight, choices: choices)
        let ranked = ranks.filter { $0.best != nil }.sorted { Double($0.rank) + $0.progress > Double($1.rank) + $1.progress }
        let name = muscle?.rawValue ?? "Overall"
        ShareSheet(title: "Share rank", subtitle: name, build: { shape in
            let story = shape == .story
            let foot = showWeight ? [CardBlock.foot("At \(TrainingSet.display(kg: bodyweight, unit: unit)) \(unit.rawValue) bodyweight")] : []
            if let one = ranked.first(where: { $0.muscle == muscle }), let best = one.best {
                let color = Palette.ranks[one.rank]
                var stats = [(label: "Best", color: Palette.muted, value: "\(liftWeight(best.kg, best.kind, unit)) × \(best.reps)", detail: best.exercise)]
                if let next = one.next {
                    stats.append((label: "For \(Ranks.names[one.rank + 1])", color: Palette.ranks[one.rank + 1], value: "\(liftWeight(next.kg, best.kind, unit, target: true)) × \(next.reps)", detail: "Same lift, same reps"))
                }
                let lifts = training.sessions.countedNames(choices: choices).filter { $0.groups.contains(one.muscle.rawValue) }.compactMap { row in
                    training.sessions.map { session in
                        var alone = session
                        alone.exercises = session.exercises.filter { LiftTable.nameKey($0.name) == row.key }
                        return alone
                    }
                    .muscleRanks(bodyweight: bodyweight, choices: choices).first { $0.muscle == one.muscle && $0.best != nil }
                }
                .sorted { Double($0.rank) + $0.progress > Double($1.rank) + $1.progress }
                .map { CardBlock.Row(name: $0.best!.exercise, detail: "\(liftWeight($0.best!.kg, $0.best!.kind, unit)) × \($0.best!.reps)", value: Ranks.names[$0.rank], color: Palette.ranks[$0.rank]) }
                return (color, [CardBlock.hero(emblem: color, label: one.muscle.rawValue, word: Ranks.names[one.rank], color: color, side: !story),
                                CardBlock.progress(one.progress, color, toGo(one.rank, one.progress)), CardBlock.stats(stats), CardBlock.rows(lifts)] + foot)
            }
            let (overall, part) = overallRank(ranks), color = Palette.ranks[overall]
            let rows = ranked.map { CardBlock.Row(name: $0.muscle.rawValue, detail: "\($0.best!.exercise) \(liftWeight($0.best!.kg, $0.best!.kind, unit)) × \($0.best!.reps)", value: Ranks.names[$0.rank], color: Palette.ranks[$0.rank]) }
                + ranks.filter { $0.best == nil }.map { CardBlock.Row(name: $0.muscle.rawValue, detail: Ranks.hint($0), value: "Unranked", color: Palette.muted) }
            return (color, [CardBlock.hero(emblem: color, label: "Overall rank", word: Ranks.names[overall], color: color, detail: toGo(overall, part), side: !story),
                            CardBlock.ladder(Ranks.names, Palette.ranks, rank: overall, part: part, labels: story), CardBlock.rows(rows)] + foot)
        }) {
            RowCard {
                Row(title: "Bodyweight", height: Size.controlRow) {
                    Seg(label: "Bodyweight on the picture", options: [(value: false, text: "Hide"), (value: true, text: "Show")], value: $showWeight, compact: true)
                }
            }
            .padding(.top, Space.s3)
        }
    }
}

/// A muscle on its own card: its name and rank, a bar toward the next, how far that is (or what to log); tapped open,
/// its best lift beside what reaches the next rank, and the exercises counting toward it. One open at a time.
private struct MuscleRow: View {
    @Environment(AppModel.self) private var model
    let rank: MuscleRank
    let unit: TrackCore.Settings.Unit
    let names: [CountedName]
    @Binding var opened: Muscle?

    var body: some View {
        let open = opened == rank.muscle
        let color = rank.best == nil ? Palette.muted : Palette.ranks[rank.rank]
        VStack(alignment: .leading, spacing: 0) {
            Button { Motion.tap { opened = open ? nil : rank.muscle } } label: {
                VStack(alignment: .leading, spacing: Space.s2) {
                    HStack(spacing: Space.s2) {
                        Text(rank.muscle.rawValue).type(.t16).foregroundStyle(Palette.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(rank.best == nil ? "Unranked" : rank.name).type(.t14).fontWeight(.semibold).foregroundStyle(color)
                        (open ? Icon.up : Icon.down).image(IconSize.small).foregroundStyle(Palette.muted)
                    }
                    Bar(value: rank.best == nil ? 0 : rank.progress, color: color)
                }
                .pad()
                .frame(maxWidth: .infinity, minHeight: Size.row, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(RowStyle(still: true))
            .accessibilityLabel("\(rank.muscle.rawValue): \(rank.best == nil ? "Unranked" : rank.name)")
            .accessibilityValue(open ? "Open" : "Closed")
            .sensoryFeedback(.selection, trigger: open)
            if open {
                VStack(alignment: .leading, spacing: Space.s4) {
                    if let best = rank.best {
                        VStack(spacing: 0) {
                            line("Best", Palette.text, best.exercise, "\(liftWeight(best.kg, best.kind, unit)) × \(best.reps)")
                            if let next = rank.next {
                                line("For \(Ranks.names[rank.rank + 1])", Palette.ranks[rank.rank + 1], "Same lift, same reps", "\(liftWeight(next.kg, best.kind, unit, target: true)) × \(next.reps)")
                                    .padding(.top, Space.s3).overlay(alignment: .top) { Palette.line.frame(height: Size.hairline) }.padding(.top, Space.s3)
                            }
                        }
                    } else if let hint = Ranks.hint(rank) {
                        Text(hint).type(.t14).foregroundStyle(Palette.muted)
                    }
                    if !names.isEmpty { Chips(label: "Counts here", rows: names) }
                    if rank.best != nil {
                        Button { model.present(RankShare(muscle: rank.muscle), tall: true) } label: {
                            Label { Text("Share \(rank.muscle.rawValue)") } icon: { Icon.upload.image(IconSize.small) }
                                .type(.t14).fontWeight(.semibold).foregroundStyle(Palette.accent).frame(minHeight: Size.control)
                        }
                    }
                }
                .more()
            }
        }
        .clipShape(Corner.card.shape)
        .raised()
    }

    /// The PWA's split-line: a title over its detail, the set at the end.
    private func line(_ title: String, _ color: Color, _ detail: String, _ value: String) -> some View {
        HStack(spacing: Space.s3) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).type(.t16).foregroundStyle(color)
                Text(detail).type(.t14).foregroundStyle(Palette.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(value).type(.t16).monospacedDigit().foregroundStyle(Palette.text)
        }
    }
}

/// Exercises as rows (the PWA's .names); tapping one asks where it counts: automatically, one muscle, or nowhere.
private struct Chips: View {
    @Environment(AppModel.self) private var model
    let label: String
    let rows: [CountedName]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).type(.t12).foregroundStyle(Palette.muted)
            ForEach(rows, id: \.key) { row in
                Button { model.present(CountsFor(row: row)) } label: {
                    HStack(spacing: Space.s3) {
                        Text(row.name).type(.t16).foregroundStyle(Palette.text).frame(maxWidth: .infinity, alignment: .leading)
                        RowValue(text: "", chevron: true)
                    }
                    .padding(.vertical, Space.s4).frame(minHeight: Size.row).contentShape(Rectangle())
                    .overlay(alignment: .top) { if row.key != rows.first?.key { Palette.line.frame(height: Size.hairline) } }
                }
                .buttonStyle(RowStyle())
                .readies { model.ready(CountsFor(row: row)) }
                .accessibilityLabel("\(row.name): choose where it counts")
            }
        }
    }
}

/// Where an exercise counts, on a sheet: automatic (what its name says), one muscle, or nowhere.
struct CountsFor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.closeSheet) private var close
    let row: CountedName

    var body: some View {
        let current = row.chosen ? row.groups.first ?? LiftTable.none : ""
        let options = [(value: "", text: "Automatic: \(row.auto.isEmpty ? "not counted" : row.auto.joined(separator: ", "))")]
            + LiftTable.groups.map { (value: $0, text: $0) } + [(value: LiftTable.none, text: "Doesn’t count")]
        SheetFrame(title: row.name, subtitle: "Counts toward") {
            RowCard {
                ForEach(options, id: \.value) { option in
                    Button { choose(option.value) } label: {
                        Row(title: option.text) {
                            if option.value == current { Icon.check.image(IconSize.medium).foregroundStyle(Palette.accent) }
                        }
                    }
                    .buttonStyle(RowStyle())
                    .accessibilityAddTraits(option.value == current ? .isSelected : [])
                }
            }
            .padding(.top, Space.s3)
        }
    }

    /// Picking the one muscle it counts toward on its own is automatic: nothing to save.
    private func choose(_ value: String) {
        let choice: String? = value.isEmpty || row.auto == [value] ? nil : value
        let lifts = model.training.settings.lifts ?? [:]
        if choice != nil, lifts[row.key] == nil, lifts.count >= Limits.liftChoices {
            model.problem("You can move up to \(Limits.grouped(Limits.liftChoices)) exercises.")
            return
        }
        model.update { training in
            var lifts = training.settings.lifts ?? [:]
            lifts[row.key] = choice
            training.settings.lifts = lifts
        }
        close()
    }
}

/// Bodyweight: the field full width and Save under it. On a sheet, saving closes it.
struct BodyweightForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.closeSheet) private var close
    let closes: Bool
    /// Filled from the first frame (SetRowView's init says why).
    @State private var text: String
    init(closes: Bool, settings: TrackCore.Settings) {
        self.closes = closes
        _text = State(initialValue: settings.bodyweight.map { TrainingSet.display(kg: $0, unit: settings.unit) } ?? "")
    }

    var body: some View {
        let unit = model.training.settings.unit
        let kg = TrainingSet.kilograms(from: text, unit: unit).flatMap { Limits.bodyweight.contains($0) ? $0 : nil }
        let save = {
            guard let kg else { return }
            model.update { $0.settings.bodyweight = kg }
            if closes { close() }
        }
        VStack(alignment: .leading, spacing: Space.s4) {
            Field(placeholder: "Bodyweight in \(unit.rawValue)", text: $text, label: "Your bodyweight in \(unit.rawValue)", keyboard: .decimalPad, submit: save)
            if kg == nil, !text.trimmingCharacters(in: .whitespaces).isEmpty {
                Text("Enter \(Limits.wholeRange(Limits.bodyweight, unit)).").type(.t14).foregroundStyle(Palette.danger)
            }
            Button("Save", action: save).buttonStyle(PrimaryStyle()).disabled(kg == nil)
        }
    }
}

/// A set's weight as it reads for its lift: "80 kg", or on bodyweight lifts "Bodyweight", "BW + 20 kg", "BW − 20 kg".
/// A target is weight you can load: to the next 2.5 kg or 5 lb, never short of the goal (assistance rounds down).
func liftWeight(_ kg: Double, _ kind: LoadKind, _ unit: TrackCore.Settings.Unit, target: Bool = false) -> String {
    let step = TrainingSet.kilograms(from: unit == .kg ? "2.5" : "5", unit: unit) ?? 2.5
    let shown = !target ? kg : kind == .assisted ? (kg / step + 1e-9).rounded(.down) * step : (kg / step - 1e-9).rounded(.up) * step
    let value = "\(TrainingSet.display(kg: shown, unit: unit)) \(unit.rawValue)"
    if kind == .weight { return value }
    return shown <= 0 ? "Bodyweight" : "BW \(kind == .assisted ? "−" : "+") \(value)"
}

/// "8% left to Strong" (counting down keeps the goal close, never 0% short of it), "Just reached Strong", or the top.
func toGo(_ rank: Int, _ progress: Double) -> String {
    rank >= Ranks.names.count - 1 ? "Top rank"
        : progress < 0.01 ? "Just reached \(Ranks.names[rank])"
        : "\(max(1, Int(((1 - progress) * 100).rounded(.up))))% left to \(Ranks.names[rank + 1])"
}
