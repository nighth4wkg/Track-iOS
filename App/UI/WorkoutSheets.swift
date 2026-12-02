import SwiftUI
import TrackCore

/// The workout's options (the PWA's sheet): Arrange exercises, Rename workout, the weight unit, Discard workout.
struct WorkoutOptions: View {
    @Environment(AppModel.self) private var model
    @Environment(\.closeSheet) private var close
    let arrange: () -> Void

    var body: some View {
        let active = model.training.active
        SheetFrame(title: active?.name ?? "Workout") {
            RowCard {
                Button { close(); arrange() } label: { Row(title: "Arrange exercises", value: "", chevron: true) }
                    .buttonStyle(RowStyle()).disabled((active?.exercises.count ?? 0) < 2)
                Button { close(); model.present(RenameWorkout(name: model.training.active?.name ?? "")) } label: { Row(title: "Rename workout", value: "", chevron: true) }
                    .buttonStyle(RowStyle())
                    .readies { model.ready(RenameWorkout(name: model.training.active?.name ?? "")) }
                Row(title: "Weight unit") {
                    Seg(label: "Weight unit", options: [(value: TrackCore.Settings.Unit.kg, text: "kg"), (value: .lb, text: "lb")],
                        value: Binding(get: { model.training.settings.unit }, set: { unit in model.update { $0.settings.unit = unit } }), compact: true)
                }
            }
            .padding(.top, Space.s3)
            // Apart on its own card, as the PWA's.
            RowCard {
                Button { close(); model.discard() } label: { Row(title: "Discard workout", tint: Palette.danger) { Icon.trash.image(IconSize.small).foregroundStyle(Palette.muted) } }
                    .buttonStyle(RowStyle())
            }
            .padding(.top, Space.s3)
        }
    }
}

/// Renaming the workout renames its split as well, so it can't take another split's name (its message shows under
/// the field, as on every split name).
struct RenameWorkout: View {
    @Environment(AppModel.self) private var model
    @Environment(\.closeSheet) private var close
    /// Filled from the first frame (SetRowView's init says why).
    @State private var name: String
    init(name: String) { _name = State(initialValue: name) }

    var body: some View {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Limits.name))
        let problem = trimmed.isEmpty ? nil : model.splitNameTaken(trimmed, except: model.training.active?.splitId)
        let save = {
            guard !trimmed.isEmpty, problem == nil else { return }
            model.update { training in
                training.active?.name = trimmed
                if let id = training.active?.splitId { training.edit(id) { $0.name = trimmed } }
            }
            close()
        }
        SheetFrame(title: "Rename workout") {
            VStack(alignment: .leading, spacing: Space.s2) {
                Field(placeholder: "Workout name", text: $name, label: "Workout name", submit: save)
                if let problem { Text(problem).type(.t14).foregroundStyle(Palette.danger) }
                Text("Your split is renamed too.").type(.t14).foregroundStyle(Palette.muted)
                Button("Save", action: save).buttonStyle(PrimaryStyle()).disabled(trimmed.isEmpty || problem != nil).padding(.top, Space.s2)
            }
            .padding(.top, Space.s3)
        }
    }
}

/// An exercise's options (the PWA's): Swap exercise, Sides (Both → Left first → Right first), Remove last set, Remove
/// exercise. It shows the exercise's latest state.
struct ExerciseOptions: View {
    @Environment(AppModel.self) private var model
    @Environment(\.closeSheet) private var close
    let exerciseId: String
    /// The exercise as last shown: removed here, the sheet keeps it as it goes down.
    @State private var shown: Exercise?

    var body: some View {
        let current = model.training.active?.exercises.first(where: { $0.id == exerciseId })
        Group { content(current ?? shown) }
            .onChange(of: current, initial: true) { _, now in if let now { shown = now } }
    }

    @ViewBuilder private func content(_ exercise: Exercise?) -> some View {
        if let exercise {
            let sides = switch exercise.startingSide { case nil: "Both"; case .left?: "Left first"; case .right?: "Right first" }
            SheetFrame(title: exercise.name) {
                RowCard {
                    Button {
                        close()
                        let training = model.training, unit = training.settings.unit
                        let inSplit = training.splits.first { $0.id == training.active?.splitId }?.exercises.contains { $0.id == exercise.id } == true
                        let swapFor = Binding(get: { model.swapToday }, set: { model.swapToday = $0 })
                        model.present(ExercisePicker(
                            replacing: exercise.name,
                            top: inSplit ? AnyView(Seg(label: "Swap for", options: [(value: true, text: "Today only"), (value: false, text: "Always")], value: swapFor)) : nil,
                            match: LiftTable.muscles(for: exercise.name, choices: training.settings.lifts ?? [:]).first ?? "Exercise",
                            detail: { name in
                                let set = training.latest(name)?.sets.first
                                return set.map { "Last \(TrainingSet.display(kg: $0.kg, unit: unit)) \(unit.rawValue) × \($0.reps.map(String.init) ?? "")" }
                            }
                        ) { name in model.swap(exercise, for: name) }, tall: true)
                    } label: { Row(title: "Swap exercise", value: "", chevron: true) }
                    .buttonStyle(RowStyle())
                    Button { model.update { $0.updateActive(exercise: exerciseId) { $0 = $0.cyclingSides() } } } label: { Row(title: "Sides", value: sides) }
                        .buttonStyle(RowStyle())
                        .accessibilityLabel("Sides: \(sides). Change")
                        .sensoryFeedback(.selection, trigger: sides)
                    if model.training.settings.suggest == true {
                        let unit = model.training.settings.unit, step = model.step(exercise.name)
                        let value = "\(model.training.settings.steps?[LiftTable.nameKey(exercise.name)] == nil ? "Auto" + dot : "")\(TrainingSet.display(kg: step, unit: unit)) \(unit.rawValue)"
                        Button { model.update { $0.cycleStep(exercise.name) } } label: { Row(title: "Weight step", value: value) }
                            .buttonStyle(RowStyle())
                            .accessibilityLabel("Weight step: \(TrainingSet.display(kg: step, unit: unit)) \(unit.rawValue). Change")
                            .sensoryFeedback(.selection, trigger: value)
                    }
                }
                .padding(.top, Space.s3)
                RowCard {
                    Button { if let last = exercise.setGroups.last?.first { model.removeSet(last.id, in: exerciseId) } } label: {
                        Row(title: "Remove last set", value: "", chevron: true, icon: .minus)
                    }
                    .buttonStyle(RowStyle()).disabled(exercise.setCount < 2)
                    Button { close(); model.removeExercise(exercise) } label: {
                        Row(title: "Remove exercise", tint: Palette.danger, value: "", chevron: true, icon: .trash)
                    }
                    .buttonStyle(RowStyle())
                }
                .padding(.top, Space.s3)
            }
        } else {
            SheetFrame(title: "Exercise") { Text("This exercise is no longer in the workout.").type(.t14).foregroundStyle(Palette.muted).padding(.top, Space.s3) }
        }
    }
}

/// Why a set's target is what it is (a tap on its Last): last time, the rule it followed, today's change, the target
/// in green. Kept as last drawn while it slides away after the set is done.
struct WhySheet: View {
    @Environment(AppModel.self) private var model
    let exerciseId: String
    let setId: String
    @State private var shown: (title: String, name: String, rows: [(name: String, value: String)])?

    var body: some View {
        let exercise = model.training.active?.exercises.first { $0.id == exerciseId }
        let index = exercise?.sets.firstIndex { $0.id == setId }
        let now = exercise.flatMap { exercise in index.flatMap { index in model.why(exercise, index).map { (title: "Set \(exercise.setLabels[index]) target", name: exercise.name, rows: $0) } } }
        if let why = now ?? shown {
            SheetFrame(title: why.title, subtitle: why.name) {
                RowCard {
                    ForEach(Array(why.rows.enumerated()), id: \.offset) { at, row in
                        Row(title: row.name, value: row.value, color: at == why.rows.count - 1 ? Palette.accent : Palette.muted)
                    }
                }
                .padding(.top, Space.s3)
            }
            .onAppear { if let now { shown = now } }
        }
    }
}
