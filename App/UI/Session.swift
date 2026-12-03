import SwiftUI
import TrackCore

/// A finished workout (the PWA's Session): its name over the day and minutes, Volume · Sets · Avg RIR tiles, each
/// exercise (tap to see its sets), the note (saved when you leave it, or tap its Done), then Repeat workout and Delete
/// workout.
struct SessionScreen: View {
    @Environment(AppModel.self) private var model
    let sessionId: String
    @State private var opened: String?
    @State private var note = ""
    @FocusState private var typing: Bool
    /// The field is made only once the note is tapped: a many-line field is a text view, the page's slowest part to build.
    @State private var editing = false

    var body: some View {
        let _ = Sampler.note("past workout body")
        if let current = model.training.sessions.first(where: { $0.id == sessionId }) {
            let unit = model.training.settings.unit
            let sets = current.completedSets
            let rir = sets.isEmpty ? 0 : Double(sets.reduce(0) { $0 + ($1.rir ?? 0) }) / Double(sets.count)
            let day = Date(timeIntervalSince1970: Double(current.finishedAt ?? current.startedAt) / 1000)
            DeepPage {
                TitleBar(title: current.name, subtitle: day.formatted(.gregorian.weekday(.wide).month(.abbreviated).day())) {
                    RoundButton(icon: .more, label: "Workout options") { model.present(SessionOptions(session: current)) }
                }
                Cells(columns: 2, spacing: Space.s3, rowSpacing: Space.s3) {
                    StatTile(label: "Duration", value: "\(current.minutes)", unit: "min")
                    StatTile(label: "Volume", value: weight(current.volume, unit, compact: true), unit: unit.rawValue)
                    StatTile(label: "Sets", value: "\(current.loggedCount)")
                    StatTile(label: "Avg RIR", value: rir.formatted(.number.precision(.fractionLength(1))))
                }
                .padding(.top, Space.s4)
                Text("Exercises").type(.t20).foregroundStyle(Palette.text).padding(.top, Space.s6).accessibilityAddTraits(.isHeader)
                VStack(spacing: Space.s3) {
                    ForEach(current.exercises) { exercise in card(exercise, unit: unit) }
                }
                .padding(.top, Space.s3)
                noteCard(current).padding(.top, Space.s6)
                // Room for the dock, so the note scrolls clear of it.
                if !typing { Color.clear.frame(height: Size.primary + floatingGap - homeIndicator) }
            }
            // Docked as a split's Start is.
            .overlay(alignment: .bottom) {
                if !typing {
                    Button { repeatWorkout(current) } label: { Label { Text("Repeat workout") } icon: { Icon.play.image(IconSize.small) } }
                        .buttonStyle(PrimaryStyle())
                        .padding(.horizontal, Space.s4)
                        .frame(maxWidth: Size.column)
                        .floatingBottom()
                        .floatingBar(Size.primary)
                }
            }
            .onAppear { Sampler.note("past workout appears"); note = current.notes ?? "" }
            .onChange(of: typing) { _, now in if !now { save(current); editing = false } }
            .onDisappear { save(current) }
        } else {
            DeepPage { TitleBar(title: "Workout", subtitle: "This workout was deleted.") }
        }
    }

    /// Done shows while typing (as the PWA's), so leaving the note, and saving it, is a tap, not a guess.
    private func noteCard(_ current: Session) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s3) {
                Text("Note").foregroundStyle(Palette.muted)
                Spacer(minLength: 0)
                if typing {
                    Button("Done") { typing = false }.fontWeight(.semibold).foregroundStyle(Palette.accent)
                        .buttonStyle(.plain).contentShape(Rectangle().inset(by: -Space.s3))
                }
            }
            .type(.t14)
            if editing {
                TextField("", text: $note, prompt: Text(prompt).foregroundStyle(Palette.placeholder), axis: .vertical)
                    .autocorrectionDisabled() // as every field (Field): no suggestion bar to build
                    .type(.t14).foregroundStyle(Palette.text).lineLimit(2...6)
                    .focused($typing)
                    .onAppear { if editing { typing = true } }
                    .onChange(of: note) { _, value in if value.count > Limits.notes { note = String(value.prefix(Limits.notes)) } }
            } else {
                // As the field shows it: at least two lines, at most six.
                ZStack(alignment: .topLeading) {
                    Text("\n").hidden()
                    Text(note.isEmpty ? prompt : note).foregroundStyle(note.isEmpty ? Palette.placeholder : Palette.text).lineLimit(6)
                }
                .type(.t14)
                .accessibilityLabel("Note").accessibilityValue(note).accessibilityAddTraits(.isButton)
            }
        }
        .pad()
        .frame(maxWidth: .infinity, alignment: .leading)
        .raised()
        .contentShape(Rectangle())
        .onTapGesture { if editing { typing = true } else { editing = true } }
    }

    private var prompt: String { "How did it go?" }

    /// The exercise and its set count; open, a line per set: "1L", "60 kg × 8", "RIR 2".
    private func card(_ exercise: Exercise, unit: TrackCore.Settings.Unit) -> some View {
        let open = opened == exercise.id
        let labels = exercise.setLabels
        return VStack(alignment: .leading, spacing: 0) {
            Button { Motion.tap { opened = open ? nil : exercise.id } } label: {
                HStack(spacing: Space.s3) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(exercise.name).type(.t16).foregroundStyle(Palette.text).multilineTextAlignment(.leading)
                        Text(count(exercise.setCount, "set") + (exercise.sets.filter(\.isValid).top.map { dot + setText($0, unit) } ?? "")).type(.t14).foregroundStyle(Palette.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    (open ? Icon.up : Icon.down).image(IconSize.medium).foregroundStyle(Palette.muted)
                }
                .padding(.horizontal, Space.s4).padding(.vertical, Space.s3)
                .frame(minHeight: Size.row)
                .contentShape(Rectangle())
            }
            .buttonStyle(RowStyle())
            .accessibilityValue(open ? "Open" : "Closed")
            if open {
                VStack(spacing: Space.s2) {
                    ForEach(Array(exercise.sets.enumerated()), id: \.element.id) { index, set in
                        HStack(spacing: Space.s3) {
                            Text(labels[index]).foregroundStyle(Palette.muted).frame(width: Space.s6)
                            Text(setText(set, unit)).foregroundStyle(Palette.text)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text("RIR \(set.rir ?? 0)").foregroundStyle(Palette.muted)
                        }
                        .type(.t14).monospacedDigit()
                    }
                }
                .more()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipShape(Corner.card.shape)
        .raised()
    }

    /// While another workout is on, it says why instead of doing nothing.
    private func repeatWorkout(_ current: Session) {
        if model.training.active == nil { model.repeatWorkout(current) } else { model.problem(TrainingError.activeWorkout.localizedDescription) }
    }

    private func save(_ current: Session) {
        let text = String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Limits.notes))
        let notes: String? = text.isEmpty ? nil : text
        guard model.training.sessions.contains(where: { $0.id == current.id }),
              notes != (model.training.sessions.first { $0.id == current.id }?.notes) else { return }
        model.update(moving: false) { training in
            guard let index = training.sessions.firstIndex(where: { $0.id == current.id }) else { return }
            training.sessions[index].notes = notes
        }
        model.show("Session note saved")
    }
}

/// A past workout's options (the PWA's sheet): Delete workout, apart on its card.
struct SessionOptions: View {
    @Environment(AppModel.self) private var model
    @Environment(\.closeSheet) private var close
    let session: Session

    var body: some View {
        SheetFrame(title: session.name) {
            RowCard {
                Button { close(); model.deleteWorkout(session) } label: { Row(title: "Delete workout", tint: Palette.danger) { Icon.trash.image(IconSize.small).foregroundStyle(Palette.muted) } }
                    .buttonStyle(RowStyle())
            }
            .padding(.top, Space.s3)
        }
    }
}
