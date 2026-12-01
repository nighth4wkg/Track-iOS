import Foundation

// Starting, editing and finishing workouts (lib/training-sessions.ts, split-templates.ts).

extension Training {
    /// The split's most recent finished workout.
    public func latestSession(of splitId: String) -> Session? {
        sessions.filter { $0.splitId == splitId && $0.finishedAt != nil }
            .max { a, b in a.finishedAt! == b.finishedAt! ? a.id < b.id : a.finishedAt! < b.finishedAt! }
    }

    /// The newest logged exercise of this name (however it's written), in any workout.
    public func latest(_ name: String) -> Exercise? {
        sessions.lazy.flatMap(\.exercises).first { exerciseKey($0.name) == exerciseKey(name) }
    }

    /// Last time's take on a workout's exercise: one swapped in for today has its own (its place's was the other one's).
    public func last(_ exercise: Exercise, previous: Session?) -> Exercise? {
        exercise.was == nil ? previous?.match(exercise) : latest(exercise.name)
    }

    /// Starts the rest timer: it runs for the rest length set in Settings.
    public mutating func startRest(now: Int = nowMillis()) { restUntil = now + settings.restSeconds * 1000 }

    /// Starts the split. Each set carries over last time's numbers (matched by exercise, else by name in order) as
    /// suggestions, not logged until marked done; with suggested numbers on, the fields start empty (the target shows
    /// in grey and moves with today's sets). The side comes from the split, so turning sides off there sticks.
    public mutating func start(_ split: Split, now: Int = nowMillis(), carryOver: Bool = true) throws {
        if active != nil { throw TrainingError.activeWorkout }
        if split.exercises.isEmpty { throw TrainingError.noExercises }
        let previous = latestSession(of: split.id)
        var byName: [String: [Exercise]] = [:]
        for exercise in previous?.exercises ?? [] { byName[exerciseKey(exercise.name), default: []].append(exercise) }
        var occurrences: [String: Int] = [:]
        let exercises = split.exercises.map { exercise -> Exercise in
            let key = exerciseKey(exercise.name), occurrence = occurrences[key, default: 0]
            occurrences[key] = occurrence + 1
            let last = previous?.exercises.first { $0.id == exercise.id }
                ?? byName[key].flatMap { $0.indices.contains(occurrence) ? $0[occurrence] : nil }
            var started = exercise
            started.sets = exercise.sets.enumerated().map { index, routineSet in
                let candidate = settings.suggest == true ? nil : carryOver ? last.flatMap { $0.sets.indices.contains(index) ? $0.sets[index] : nil } : routineSet
                let saved = candidate.flatMap { $0.isValid ? $0 : nil }
                return TrainingSet(kg: saved?.kg, reps: saved?.reps, rir: saved?.rir, side: routineSet.side)
            }
            return started
        }
        active = Session(name: split.name, exercises: exercises, splitId: split.id, startedAt: now)
        restUntil = nil
    }

    /// Saves the active workout to the history: only sets marked done, and only exercises with any. The split takes
    /// the workout's shape now, not while it runs, so a discarded workout leaves the split as it was.
    public mutating func finish(now: Int = nowMillis()) throws {
        guard var session = active else { throw TrainingError.noActiveWorkout }
        if now < session.startedAt { throw TrainingError.finishBeforeStart }
        if session.completedSets.isEmpty { throw TrainingError.nothingLogged }
        syncRoutine()
        session.finishedAt = now
        session.exercises = session.exercises.compactMap { exercise in
            var kept = exercise
            // History keeps what was really done; `was` and `keptFrom` only matter while the workout runs.
            (kept.was, kept.keptFrom) = (nil, nil)
            kept.sets = exercise.sets.filter { $0.done && $0.isValid }
            return kept.sets.isEmpty ? nil : kept
        }
        sessions.insert(session, at: 0)
        active = nil
        restUntil = nil
    }

    /// Drops the active workout without saving it.
    public mutating func discard() {
        active = nil
        restUntil = nil
    }

    /// Changes one split.
    public mutating func edit(_ splitId: String, _ change: (inout Split) -> Void) {
        guard let index = splits.firstIndex(where: { $0.id == splitId }) else { return }
        change(&splits[index])
    }

    /// Changes one exercise of the active workout.
    public mutating func updateActive(exercise id: String, _ change: (inout Exercise) -> Void) {
        guard let index = active?.exercises.firstIndex(where: { $0.id == id }) else { return }
        change(&active!.exercises[index])
    }

    /// Gives the split the active workout's shape (its name, exercises, set counts and sides), so the next start
    /// begins from it. Numbers are not copied into the split. Sets kept from before a swap are no slot of the split;
    /// the slot they came from keeps the split's own sets, and one swapped for today goes back to its split's name.
    public mutating func syncRoutine() {
        guard let active, let index = splits.firstIndex(where: { $0.id == active.splitId }) else { return }
        let routine = splits[index]
        let swapped = Set(active.exercises.compactMap(\.keptFrom))
        let slots = active.exercises.filter { $0.keptFrom == nil }.map { exercise in
            var slot = exercise
            if swapped.contains(exercise.id), let own = routine.exercises.first(where: { $0.id == exercise.id }) { slot.sets = own.sets }
            return slot
        }
        let same = routine.name == active.name && routine.exercises.count == slots.count
            && zip(routine.exercises, slots).allSatisfy { r, a in
                r.id == a.id && r.name == (a.was ?? a.name) && r.sets.count == a.sets.count
                    && zip(r.sets, a.sets).allSatisfy { $0.side == $1.side }
            }
        if same { return }
        splits[index].name = active.name
        splits[index].exercises = slots.map { exercise in
            var shape = exercise
            (shape.name, shape.was) = (exercise.was ?? exercise.name, nil)
            shape.sets = exercise.sets.map { TrainingSet(side: $0.side) }
            return shape
        }
    }

    /// Swaps an active exercise for `name`. Sets already done stay with the old exercise, as a card of its own just
    /// before (keptFrom: saved under its real name, never a split slot); the swapped one takes the sets still to do, or
    /// one fresh set when none are left. A one-sided pair moves whole. With no set done it is only renamed. `was`: the
    /// name its split keeps (today only). `keptId`: the kept card's id, for Undo.
    public mutating func swapActive(_ id: String, for name: String, was: String? = nil, keptId: String = newID()) {
        guard var exercises = active?.exercises, let at = exercises.firstIndex(where: { $0.id == id }) else { return }
        var old = exercises[at]
        old.was = nil
        let groups = Exercise.groups(old.sets)
        let done = groups.filter { $0.contains(where: \.done) }.flatMap { $0 }
        let left = groups.filter { !$0.contains(where: \.done) }.flatMap { $0 }
        var swapped = old
        swapped.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        swapped.was = was.flatMap { $0 != name ? $0 : nil }
        swapped.sets = done.isEmpty ? old.sets : !left.isEmpty ? left : [TrainingSet(side: Exercise.firstSide(for: name))]
        exercises[at] = swapped
        if !done.isEmpty {
            var kept = Exercise(id: keptId, name: old.name, sets: done)
            kept.keptFrom = old.keptFrom ?? old.id
            exercises.insert(kept, at: at)
        }
        active?.exercises = exercises
    }

    /// Undoes swapActive for the same workout, losing nothing done since: every set on both cards comes back as it is
    /// now, the swap's sets in their first order, sets added to the kept card after the last of its own, sets added to
    /// the swapped card at the end; only the fresh set the swap added goes, while still untouched. `splitName`: the
    /// slot's name in the split, put back too (a swap for good). False when the workout or the card is gone.
    public mutating func unswapActive(session: String, before: Exercise, keptId: String, splitName: String? = nil) -> Bool {
        guard let active, active.id == session, let now = active.exercises.first(where: { $0.id == before.id }) else { return false }
        let kept = active.exercises.first { $0.id == keptId && $0.name == before.name }
        let mine = Set(before.sets.map(\.id))
        var current: [String: TrainingSet] = [:]
        for set in (kept?.sets ?? []) + now.sets { current[set.id] = set }
        let keptAdded = kept?.sets.filter { !mine.contains($0.id) } ?? []
        let added = now.sets.filter { !mine.contains($0.id) }
        let groups = Exercise.groups(before.sets)
        let fresh = groups.allSatisfy({ $0.contains(where: \.done) }) && added.first.map { !$0.done && $0.kg == nil && $0.reps == nil && $0.rir == nil } == true
            ? added.first?.id : nil
        let moved = Set(groups.filter { $0.contains(where: \.done) }.flatMap { $0 }.map(\.id))
        let last = before.sets.lastIndex { moved.contains($0.id) }
        var back = before
        back.sets = before.sets.enumerated().flatMap { index, set in (current[set.id].map { [$0] } ?? []) + (index == last ? keptAdded : []) }
            + added.filter { $0.id != fresh }
        self.active?.exercises = active.exercises.filter { $0.id != kept?.id }.map { $0.id == now.id ? back : $0 }
        if let splitName, let index = splits.firstIndex(where: { $0.id == active.splitId }),
           let at = splits[index].exercises.firstIndex(where: { $0.id == before.id }) {
            splits[index].exercises[at].name = splitName
        }
        return true
    }
}

extension Session {
    /// This workout's take on an exercise: the same one, else one of the same name (last time's, for a workout now).
    public func match(_ exercise: Exercise) -> Exercise? {
        exercises.first { $0.id == exercise.id || exerciseKey($0.name) == exerciseKey(exercise.name) }
    }
}

// MARK: Starter splits

public struct SplitTemplate: Sendable, Identifiable {
    public let name: String
    public let exercises: [String]
    public var id: String { name }

    /// One tap gives a new user a split they can start straight away. Names match the exercise library.
    public static let all = [
        SplitTemplate(name: "Push", exercises: ["Bench press", "Overhead press", "Incline dumbbell press", "Dumbbell lateral raise", "Triceps pushdown"]),
        SplitTemplate(name: "Pull", exercises: ["Pull-up", "Barbell row", "Lat pulldown", "Face pull", "Dumbbell curl"]),
        SplitTemplate(name: "Legs", exercises: ["Back squat", "Romanian deadlift", "Leg press", "Lying leg curl", "Standing calf raise"]),
        SplitTemplate(name: "Full body", exercises: ["Back squat", "Bench press", "Barbell row", "Overhead press", "Romanian deadlift"]),
    ]

    /// A new split from the template: each exercise starts with three empty sets.
    public func makeSplit() -> Split { Split(name: name, exercises: exercises.map(Exercise.new(named:))) }
}
