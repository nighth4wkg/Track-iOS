import SwiftUI
import TrackCore

/// A month's recap (the PWA's Recap.tsx): the days ring, the tiles, the best lift, the new bests and the rank changes,
/// each rising in under the last; share it as a picture.
struct MonthRecapScreen: View {
    @Environment(AppModel.self) private var model
    let year: Int
    let month: Int

    var body: some View {
        let training = model.training, unit = training.settings.unit
        if let recap = training.sessions.monthRecap(year: year, month: month) {
            let first = Calendars.local.date(from: DateComponents(year: year, month: month))!
            let name = first.formatted(.dateTime.month(.wide))
            let goal = MonthRecap.goal(training.settings.weeklyGoal, year: year, month: month)
            let change = recap.before > 0 ? Int(((recap.volume - recap.before) / recap.before * 100).rounded()) : 0
            let ranked = rose(training, first)
            DeepPage {
                TitleBar(title: "\(name) recap", subtitle: "\(first.formatted(.dateTime.month(.abbreviated).day())) – \(Calendars.local.range(of: .day, in: .month, for: first)!.count), \(String(year))") {
                    RoundButton(icon: .upload, label: "Share recap") { model.present(share(recap, name: name, ranked: ranked, change: change), tall: true) }
                }
                HStack(spacing: Space.s4) {
                    Ring(value: min(1, Double(recap.days.count) / Double(goal)), size: Rings.level.size, stroke: Rings.level.stroke, label: "\(recap.days.count) of \(goal) training days") {
                        VStack(spacing: 0) {
                            Text("Days").type(.t12).foregroundStyle(Palette.muted)
                            Text("\(recap.days.count)").type(.t28).monospacedDigit().foregroundStyle(Palette.accent)
                        }
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        if recap.before > 0 {
                            Text("\(change < 0 ? "−" : "+")\(abs(change))%").type(.t28).monospacedDigit().foregroundStyle(change < 0 ? Palette.text : Palette.accent)
                            Text("volume vs \(Calendars.local.date(byAdding: .month, value: -1, to: first)!.formatted(.dateTime.month(.wide)))").type(.t14).foregroundStyle(Palette.muted)
                        } else {
                            (Text(weight(recap.volume, unit)).monospacedDigit() + Text(" \(unit.rawValue)").font(.system(size: TextStyle.t14.size)).foregroundColor(Palette.muted))
                                .type(.t28).foregroundStyle(Palette.text)
                            Text("volume in \(name)").type(.t14).foregroundStyle(Palette.muted)
                        }
                        Group {
                            if recap.days.count >= goal { Badge(text: "Goal met") } else { Badge(text: "\(recap.days.count) of \(goal) days", plain: true) }
                        }
                        .padding(.top, Space.s2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .pad()
                .raised()
                .padding(.top, Space.s4)
                .rises(0)
                Grid(horizontalSpacing: Space.s3, verticalSpacing: Space.s3) {
                    GridRow {
                        StatTile(label: "Workouts", value: "\(recap.workouts)")
                        StatTile(label: "Volume", value: weight(recap.volume, unit), unit: unit.rawValue)
                    }
                    GridRow {
                        StatTile(label: "Sets", value: "\(recap.sets)")
                        StatTile(label: "Streak", value: "\(recap.streak)", unit: "wk")
                    }
                }
                .padding(.top, Space.s3)
                .rises(1)
                if let lift = recap.lift {
                    VStack(alignment: .leading, spacing: 0) {
                        heading("Best lift")
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: Space.s2) {
                                Text(set(lift.kg, lift.reps, unit)).type(.t20).monospacedDigit().foregroundStyle(Palette.text)
                                if lift.fresh { Badge(text: "New best") }
                            }
                            Text(lift.exercise + dot + short(lift.time)).type(.t14).foregroundStyle(Palette.muted).lineLimit(1)
                        }
                        .pad()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .raised()
                        .padding(.top, Space.s3)
                    }
                    .rises(2)
                }
                if !recap.bests.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        heading("New bests")
                        VStack(spacing: Space.s2) {
                            ForEach(recap.bests.indices, id: \.self) { index in
                                let best = recap.bests[index]
                                // The name has the row's whole width and the sets go under it (owner: at 320 beside it took three lines).
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(best.now.exercise).type(.t16).foregroundStyle(Palette.text).lineLimit(1)
                                    (Text(set(best.now.kg, best.now.reps, unit)).fontWeight(.semibold).foregroundColor(Palette.text).monospacedDigit()
                                        + Text(dot + "was " + set(best.was.kg, best.was.reps, unit)))
                                        .type(.t14).foregroundStyle(Palette.muted).lineLimit(1)
                                }
                                .padding(Space.s4)
                                .frame(maxWidth: .infinity, minHeight: Size.row, alignment: .leading)
                                .raised()
                            }
                        }
                        .padding(.top, Space.s3)
                    }
                    .rises(3)
                }
                if !ranked.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        heading("Rank changes")
                        VStack(spacing: Space.s2) {
                            ForEach(ranked, id: \.muscle) { rank in
                                HStack(spacing: Space.s2) {
                                    Text(rank.muscle).type(.t16).foregroundStyle(Palette.text).frame(maxWidth: .infinity, alignment: .leading)
                                    Text(Ranks.names[rank.from]).type(.t14).fontWeight(.semibold).foregroundStyle(Palette.ranks[rank.from])
                                    Icon.next.image(IconSize.small).foregroundStyle(Palette.muted)
                                    Text(Ranks.names[rank.to]).type(.t14).fontWeight(.semibold).foregroundStyle(Palette.ranks[rank.to])
                                }
                                .padding(Space.s4)
                                .frame(minHeight: Size.row)
                                .raised()
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("\(rank.muscle): \(Ranks.names[rank.from]) to \(Ranks.names[rank.to])")
                            }
                        }
                        .padding(.top, Space.s3)
                    }
                    .rises(4)
                }
            }
        } else {
            // A month left empty (its last workout deleted) has nothing to show.
            DeepPage { TitleBar(title: "Recap") }.onAppear { model.back() }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).type(.t20).foregroundStyle(Palette.text).padding(.top, Space.s6).accessibilityAddTraits(.isHeader)
    }

    private func set(_ kg: Double, _ reps: Int, _ unit: TrackCore.Settings.Unit) -> String { setText(TrainingSet(kg: kg, reps: reps), unit) }
    private func short(_ time: Int) -> String { Date(timeIntervalSince1970: Double(time) / 1000).formatted(.dateTime.month(.abbreviated).day()) }

    /// Muscles whose rank rose in the month: the rank from every workout before it, against the rank at its end.
    private func rose(_ training: Training, _ first: Date) -> [(muscle: String, from: Int, to: Int)] {
        guard let bodyweight = training.settings.bodyweight else { return [] }
        let until = { (date: Date) in training.sessions.filter { ($0.finishedAt ?? .max) < millis(date) }.muscleRanks(bodyweight: bodyweight, choices: training.settings.lifts ?? [:]) }
        let was = Dictionary(until(first).map { ($0.muscle, $0) }, uniquingKeysWith: { first, _ in first })
        return until(Calendars.local.date(byAdding: .month, value: 1, to: first)!).compactMap { rank in
            guard rank.best != nil, let before = was[rank.muscle], before.best != nil, rank.rank > before.rank else { return nil }
            return (rank.muscle.rawValue, before.rank, rank.rank)
        }
    }

    /// The picture, as V1's recap card: the month's workouts, its totals and the best lift, then as many rows as fit:
    /// the ranks that rose, the new bests, then the lifts trained most.
    private func share(_ recap: MonthRecap, name: String, ranked: [(muscle: String, from: Int, to: Int)], change: Int) -> some View {
        let unit = model.training.settings.unit
        let bested = Set(recap.bests.map { exerciseKey($0.now.exercise) })
        let rows = ranked.map { CardBlock.Row(name: $0.muscle, value: Ranks.names[$0.to], color: Palette.ranks[$0.to], from: (Ranks.names[$0.from], Palette.ranks[$0.from])) }
            + recap.bests.map { CardBlock.Row(name: $0.now.exercise, detail: "New best" + dot + "was " + set($0.was.kg, $0.was.reps, unit), value: set($0.now.kg, $0.now.reps, unit), color: Palette.text) }
            + lifted().filter { !bested.contains(exerciseKey($0.name)) }.map { CardBlock.Row(name: $0.name, value: count($0.sets, "set"), color: Palette.muted) }
        let volume = (label: "Volume", value: weight(recap.volume, unit), unit: Optional(unit.rawValue)), streak = (label: "Streak", value: "\(recap.streak)", unit: Optional("wk"))
        let best = recap.lift.map { CardBlock.best("Best lift", set($0.kg, $0.reps, unit), badge: $0.fresh ? "New best" : nil, $0.exercise) }
        let stamp = "\(name) \(String(year))"
        return ShareSheet(title: "Share recap", subtitle: stamp, stamp: stamp) { shape in
            if shape == .square {
                return (Palette.accent, [CardBlock.lines([(count(recap.workouts, "workout"), .t28, Palette.text),
                    (count(recap.days.count, "training day") + (recap.before > 0 ? dot + "\(change < 0 ? "−" : "+")\(abs(change))% volume" : ""), .t14, Palette.muted)]),
                    CardBlock.tiles([volume, streak])] + (best.map { [$0] } ?? []) + [CardBlock.rows(rows)])
            }
            return (Palette.accent, [CardBlock.hero(label: "My month", word: "\(recap.workouts)", color: Palette.text, detail: recap.workouts == 1 ? "workout" : "workouts", plain: true),
                CardBlock.tiles([volume, streak, (label: "Sets", value: "\(recap.sets)", unit: nil), (label: "New bests", value: "\(recap.bests.count)", unit: nil)])]
                + (best.map { [$0] } ?? []) + [CardBlock.rows(rows), CardBlock.foot("Logged in Track")])
        }
    }

    /// The month's lifts by sets done (a left + right pair is one set), most first.
    private func lifted() -> [(name: String, sets: Int)] {
        var sets: [String: (name: String, sets: Int)] = [:], order: [String] = []
        for session in model.training.sessions.finished {
            let done = Calendars.local.dateComponents([.year, .month], from: Date(timeIntervalSince1970: Double(session.finishedAt!) / 1000))
            guard done.year == year, done.month == month else { continue }
            for exercise in session.exercises {
                let key = exerciseKey(exercise.name), count = Exercise.groups(exercise.sets.filter { $0.done && $0.isValid }).count
                guard count > 0 else { continue }
                if sets[key] == nil { order.append(key) }
                sets[key] = (exercise.name, (sets[key]?.sets ?? 0) + count)
            }
        }
        let items = order.compactMap { sets[$0] }
        return items.indices.sorted { (a: Int, b: Int) -> Bool in items[a].sets == items[b].sets ? a < b : items[a].sets > items[b].sets }.map { items[$0] }
    }
}
