import Foundation

// Suggested numbers for a set: last time's, moved by one rule. Reps first, then weight (lib/suggested-sets.ts).

public enum Suggest {
    /// The rep range, the RIR a set aims for, what counts as hard or easy today, and the weight steps (kg) to pick
    /// from when nothing logged shows the exercise's own. Two steps closer than `near` are the same (a pound step in kg).
    public static let bottom = 8, top = 12, aim = 2, hard = 0, easy = 4
    public static let step = 2.5, steps = [1, 2, 2.5, 5, 10.0], stepsLb = [2.5, 5, 10, 20.0], near = 0.01

    public enum Rule: Equatable { case same, rep, weight }

    private static func round(_ kg: Double) -> Double { (kg * 100).rounded() / 100 }

    /// The exercise's weight step in kg: the smallest gap between the weights logged for it (a machine's stack shows
    /// as its own gap), or the usual 2.5 while it has fewer than two weights.
    public static func weightStep(_ sessions: [Session], _ name: String) -> Double {
        let key = exerciseKey(name)
        let weights = Set(sessions.flatMap(\.exercises).filter { exerciseKey($0.name) == key }
            .flatMap(\.sets).filter { $0.done && $0.isValid }.compactMap(\.kg)).sorted()
        let gap = zip(weights.dropFirst(), weights).map { $0 - $1 }.min()
        return gap.map(round) ?? step
    }

    /// The rule `last` moves by: a harder set the same again; at the top of the range a weight step, unless it was
    /// done with the body alone at 0 kg (`held`), which goes on by one more rep up to the limit; else one more rep.
    public static func nextRule(_ last: TrainingSet, held: Bool) -> Rule {
        let reps = last.reps ?? 0
        if (last.rir ?? 0) < aim { return .same }
        if reps < top { return .rep }
        if !held { return .weight }
        return reps < Limits.reps ? .rep : .same
    }

    /// What to aim for after `last`, by nextRule. `shift` moves the weight by whole steps, never below 0. `bodyOnly`:
    /// a move with no weight to add (a sit-up, or a name last logged at 0 kg); from 0 kg it stays at 0 kg.
    public static func set(after last: TrainingSet?, step: Double, shift: Int = 0, bodyOnly: Bool = false) -> TrainingSet? {
        guard let last, last.done, last.isValid, let kg = last.kg, let reps = last.reps else { return nil }
        let held = bodyOnly && kg == 0
        let next: (kg: Double, reps: Int) = switch nextRule(last, held: held) {
        case .weight: (kg + step, bottom)
        case .rep: (kg, reps + 1)
        case .same: (kg, reps)
        }
        return TrainingSet(kg: held ? 0 : max(0, round(next.kg + Double(shift) * step)), reps: next.reps, rir: aim)
    }

    /// How many steps today's done sets move the set at `index`: one off for each set with nothing left, one on for
    /// each very easy one. A left and right pair counts once, by its harder side.
    public static func todayShift(_ sets: [TrainingSet], _ index: Int) -> Int {
        var shift = 0
        for group in Exercise.groups(sets) {
            if sets.indices.contains(index), group.contains(where: { $0.id == sets[index].id }) { break }
            guard group.allSatisfy(\.done) else { continue }
            let rir = group.map { $0.rir ?? aim }.min() ?? aim
            shift += rir <= hard ? -1 : rir >= easy ? 1 : 0
        }
        return shift
    }

    /// Last time's set a target follows: past last time's count, an added set goes by last time's final set, unless
    /// it's one side of a pair.
    public static func lastOf(_ exercise: Exercise, _ index: Int, last: Exercise?) -> TrainingSet? {
        guard let sets = last?.sets else { return nil }
        if sets.indices.contains(index) { return sets[index] }
        return exercise.sets.indices.contains(index) && exercise.sets[index].side != nil ? nil : sets.last
    }

    /// Each set's target, grey in its empty fields (nil once done, or with nothing last time). `adapt`: today's hard
    /// and easy sets move the later ones. `repsOnly`: no weight to add.
    public static func targets(_ exercise: Exercise, last: Exercise?, step: Double, adapt: Bool, repsOnly: Bool) -> [TrainingSet?] {
        exercise.sets.indices.map { index in
            exercise.sets[index].done ? nil
                : set(after: lastOf(exercise, index, last: last), step: step, shift: adapt ? todayShift(exercise.sets, index) : 0, bodyOnly: repsOnly)
        }
    }

    /// Why a target is what it is: last time, the rule it followed, today's change (when there is one), the target.
    public static func why(last: TrainingSet, target: TrainingSet, step: Double, repsOnly: Bool, unit: Settings.Unit) -> [(name: String, value: String)] {
        let kg = { (value: Double) in "\(TrainingSet.display(kg: value, unit: unit)) \(unit.rawValue)" }
        let reps = last.reps ?? 0, rir = last.rir ?? 0, lastKg = last.kg ?? 0
        // Today's change as applied: none at 0 kg going lighter, nor on a move with no weight to add.
        let shift = (target.kg ?? 0) - (set(after: last, step: step, bodyOnly: repsOnly)?.kg ?? 0)
        let rule = nextRule(last, held: repsOnly && lastKg == 0)
        let text = rule == .weight ? "\(reps) reps: +\(kg(step)), \(bottom) reps"
            : "\(rir < aim || reps < top ? "RIR \(rir)" : "\(reps) reps"): \(rule == .rep ? "one more rep" : "same again")"
        return [("Last time", "\(kg(lastKg)) × \(reps) · RIR \(rir)"), ("Rule", text)]
            + (shift == 0 ? [] : [("Today", "Earlier sets: \(shift > 0 ? "+" : "−")\(kg(abs(shift)))")])
            + [("Target", "\(kg(target.kg ?? 0)) × \(target.reps ?? 0)")]
    }

    /// The names (nameKey) whose newest finished workout logged them at 0 kg only: done with the body alone, so an
    /// empty weight there is 0 too, with no word list. A weight logged since ends it at once; a name never logged
    /// isn't in it. Every exercise of that name in that workout counts.
    public static func loggedBodyOnly(_ sessions: [Session]) -> Set<String> {
        var newest: [String: (at: Int, zero: Bool)] = [:]
        for session in sessions {
            let at = session.finishedAt ?? session.startedAt
            for exercise in session.exercises {
                let sets = exercise.sets.filter { $0.done && $0.isValid }
                guard !sets.isEmpty else { continue }
                let key = LiftTable.nameKey(exercise.name), zero = sets.allSatisfy { $0.kg == 0 }
                if let seen = newest[key], at <= seen.at {
                    if at == seen.at { newest[key]!.zero = seen.zero && zero }
                } else {
                    newest[key] = (at, zero)
                }
            }
        }
        return Set(newest.filter(\.value.zero).keys)
    }
}

extension Training {
    /// Auto, then each step (round numbers in the unit shown), then Auto again, as Sides cycles.
    public mutating func cycleStep(_ name: String) {
        let key = LiftTable.nameKey(name), unit = settings.unit
        let choices = unit == .lb ? Suggest.stepsLb.map { $0 / Limits.poundsPerKilogram } : Suggest.steps
        let own = settings.steps?[key]
        let at = own.map { own in (choices.firstIndex { abs($0 - own) < Suggest.near } ?? choices.count) + 1 } ?? 0
        var steps = settings.steps ?? [:]
        steps[key] = choices.indices.contains(at) ? choices[at] : nil
        settings.steps = steps
    }
}
