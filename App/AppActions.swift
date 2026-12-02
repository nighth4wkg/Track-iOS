import Foundation
import TrackCore

/// The workout's actions that ask first or can be undone, as on the website (hooks/use-workout-actions.ts).
extension AppModel {
    /// Ends the rest: Skip, in Track and on the Live Activity. With none to end (the Live Activity still showing one
    /// that ran out), it only puts the Live Activity right; there's nothing to save.
    func skipRest() {
        if training.restUntil != nil { update { $0.restUntil = nil } } else if training.active != nil { RestLive.idle() } else { RestLive.end() }
    }

    /// The rest's −15s and +15s, as the PWA's: from now if none is running; one pushed into the past ends.
    func shiftRest(by seconds: Int) {
        update { training in
            let until = (training.restUntil ?? nowMillis()) + seconds * 1000
            training.restUntil = until > nowMillis() ? until : nil
        }
    }

    /// Removes a set as counted (both sides of a pair); an exercise's only set takes the exercise with it. One Undo
    /// brings it back.
    func removeSet(_ setId: String, in exerciseId: String) {
        guard let active = training.active, let exercise = active.exercises.first(where: { $0.id == exerciseId }),
              let group = exercise.setGroups.first(where: { $0.contains { $0.id == setId } }),
              let index = exercise.sets.firstIndex(where: { $0.id == group[0].id }) else { return }
        if exercise.setCount == 1 { removeExercise(exercise); return }
        let sessionId = active.id, ids = Set(group.map(\.id))
        update { $0.updateActive(exercise: exerciseId) { $0.sets.removeAll { ids.contains($0.id) } } }
        show("Set removed.") { [weak self] in
            guard let self, training.active?.id == sessionId,
                  let exercise = training.active?.exercises.first(where: { $0.id == exerciseId }),
                  !exercise.sets.contains(where: { ids.contains($0.id) }) else { return false }
            update { $0.updateActive(exercise: exerciseId) { $0.sets.insert(contentsOf: group, at: min(index, $0.sets.count)) } }
            return true
        }
    }

    /// Removes an exercise from the workout at once, with Undo (its split keeps it).
    func removeExercise(_ exercise: Exercise) {
        guard let active = training.active, let index = active.exercises.firstIndex(where: { $0.id == exercise.id }) else { return }
        let sessionId = active.id
        update { $0.active?.exercises.remove(at: index) }
        show("Exercise removed.") { [weak self] in
            guard let self, let active = training.active, active.id == sessionId, !active.exercises.contains(where: { $0.id == exercise.id }) else { return false }
            update { $0.active?.exercises.insert(exercise, at: min(index, active.exercises.count)) }
            return true
        }
    }

    /// Swaps a workout's exercise (swapActive): sets already done stay on the old one, as a card of its own. For today
    /// only its split keeps the name it had; always, the split changes too, which asks first. Undo puts it back.
    func swap(_ exercise: Exercise, for name: String) {
        guard let active = training.active else { return }
        let slot = training.splits.first { $0.id == active.splitId }?.exercises.first { $0.id == exercise.id }
        let today = slot != nil && swapToday
        let before = active.exercises.first { $0.id == exercise.id } ?? exercise
        let keptId = newID(), splitName = today ? nil : slot?.name
        let change: () -> Void = { [weak self] in
            guard let self else { return }
            update { training in
                training.swapActive(exercise.id, for: name, was: today ? before.was ?? before.name : nil, keptId: keptId)
                if !today { training.edit(active.splitId) { if let at = $0.exercises.firstIndex(where: { $0.id == exercise.id }) { $0.exercises[at].name = name } } }
            }
            show(today ? "Swapped for today." : "Swapped.") { [weak self] in
                guard let self else { return false }
                var next = training
                guard next.unswapActive(session: active.id, before: before, keptId: keptId, splitName: splitName) else { return false }
                update { $0 = next }
                return true
            }
        }
        if today || slot == nil { change(); return }
        confirm = Confirm(title: "Use \(name) instead?", message: "Your split changes too.", label: "Swap", action: change)
    }

    /// The owner's rule, as the PWA's: a workout saves only when every set is done (the header's count is full).
    func finish() {
        guard let active = training.active else { return }
        guard active.exercises.doneCount >= active.exercises.plannedCount else { problem("Mark all exercises done first."); return }
        save()
    }

    /// Each muscle's rank, kept until the workouts, the bodyweight or the lifts' choices change.
    func ranks(of sessions: [Session], bodyweight: Double, choices: [String: String]) -> [MuscleRank] {
        derived("ranks", of: sessions, at: "\(bodyweight) \(Self.signature(choices))") { $0.muscleRanks(bodyweight: bodyweight, choices: choices) }
    }

    /// The lifts' choices as one key.
    static func signature(_ choices: [String: String]) -> String {
        choices.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "|")
    }

    func save() {
        // As the tabs work them out (their keys): before, already known from the tabs; after, worked out once for the
        // recap and the tabs it goes back to (each worked out here took ~20 ms of Finish's tap: build 107).
        let xp = { [self] in derived("xp") { Experience.progress(of: $0) } }
        let bodyweight = training.settings.bodyweight
        let choices = training.settings.lifts ?? [:]
        let ranked = { [self] in bodyweight.map { self.ranks(of: training.sessions, bodyweight: $0, choices: choices) } ?? [] }
        let before = xp(), ranksBefore = ranked(), kept = training.active
        update { try $0.finish(); $0.awardLatestQuests() }
        guard training.active == nil, let session = training.sessions.first, session.finishedAt != nil else { return }
        let after = xp(), ranksAfter = ranked()
        leave(kept, after: CompleteScreen.settles)
        go(.progress)
        finished = Finished(id: session.id, xp: after.total - before.total, level: after.level, leveledUp: after.level > before.level,
                            rankUps: zip(ranksBefore, ranksAfter).filter { $1.best != nil && $1.rank > $0.rank }.map { "\($1.muscle.rawValue) → \($1.name)" })
        // Last, so the recap takes the workout's place in one step.
        workoutOpen = false
    }

    /// The workout's screen stays made, out of sight, until what replaces it has arrived: taking its cards down was
    /// part of the recap's first frame (Finish 49 ms late, CardView deinit in its samples: build 117). After Finish
    /// it waits for the recap's badges too: kept in the window, it came down in their pop (25 ms late, build 130).
    private func leave(_ workout: Session?, after wait: Double = Motion.settled) {
        leaving = workout
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            self?.leaving = nil
            Sampler.note("workout screen taken down")
            self?.prepareHome()
        }
    }

    func discard() {
        confirm = Confirm(title: "Discard this workout?", message: "Logged sets won’t be saved.", label: "Discard workout", destructive: true) { [weak self] in
            guard let self, let kept = training.active else { return }
            update { $0.discard() }
            leave(kept)
            workoutOpen = false
            show("Workout discarded.") { [weak self] in
                guard let self, training.active == nil else { return false }
                update { $0.active = kept }
                return true
            }
        }
    }

    /// A split name already used by another split (`except`: the one being renamed), as the naming dialog's problem.
    func splitNameTaken(_ name: String, except id: String? = nil) -> String? {
        let wanted = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Limits.name))
        return training.splits.contains { $0.id != id && $0.name.caseInsensitiveCompare(wanted) == .orderedSame } ? "You already have a split called \(wanted)." : nil
    }

    func deleteSplit(_ split: Split) {
        confirm = Confirm(title: "Delete \(split.name)?", message: "Its past workouts stay in History.", label: "Delete split",
                          destructive: true) { [weak self] in
            guard let self, let index = training.splits.firstIndex(where: { $0.id == split.id }) else { return }
            pages.removeAll { $0 == .split(split.id) }
            update { $0.splits.remove(at: index) }
            show("Split deleted.") { [weak self] in
                guard let self, !training.splits.contains(where: { $0.id == split.id }) else { return false }
                update { $0.splits.insert(split, at: min(index, $0.splits.count)) }
                return true
            }
        }
    }

    /// Deletes a finished workout, after asking, with Undo.
    func deleteWorkout(_ session: Session) {
        confirm = Confirm(title: "Delete this workout?", message: "Its sets and XP go too. You can undo.",
                          label: "Delete workout", destructive: true) { [weak self] in
            guard let self, let index = training.sessions.firstIndex(where: { $0.id == session.id }) else { return }
            pages.removeAll { $0 == .session(session.id) }
            update { $0.sessions.remove(at: index) }
            show("Workout deleted.") { [weak self] in
                guard let self, !training.sessions.contains(where: { $0.id == session.id }) else { return false }
                update { $0.sessions.insert(session, at: min(index, $0.sessions.count)) }
                return true
            }
        }
    }
}

extension Training {
    /// Like updateActive, for a change that can fail (marking a set done without numbers).
    mutating func updateActiveThrowing(exercise id: String, _ change: (inout Exercise) throws -> Void) throws {
        guard let index = active?.exercises.firstIndex(where: { $0.id == id }) else { return }
        try change(&active!.exercises[index])
    }
}
