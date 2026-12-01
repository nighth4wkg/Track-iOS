import Foundation

// Muscle ranks (lib/muscle-ranks.ts): each muscle group's rank from its strongest ranked lift, as an estimated one-rep
// max relative to bodyweight. A rough guide for general lifters, not a competitive table. Which lift a name counts as,
// and how its weight reads, comes from LiftTable.

/// The rank groups. LiftTable.groups holds the same names in the same order (RankTests checks it).
public enum Muscle: String, CaseIterable, Sendable { case chest = "Chest", back = "Back", shoulders = "Shoulders", arms = "Arms", legs = "Legs" }

/// How a set's weight reads: plain weight, added to bodyweight, or assistance taken off it.
public enum LoadKind: String, Sendable { case weight, added, assisted }

public enum Ranks {
    public static let names = ["Starter", "Novice", "Solid", "Strong", "Elite"]

    /// How much higher a lift's bars sit at this bodyweight than at the table's reference: over 1 for a lighter lifter,
    /// under 1 for a heavier one, the bodyweight held to the table's range.
    public static func barScale(_ bodyweight: Double) -> Double {
        let scale = LiftTable.file.bodyweightScale
        return pow(scale.reference / Swift.min(scale.to, Swift.max(scale.from, bodyweight)), 1 - scale.power)
    }

    /// What an unranked muscle asks for: fewer reps when its sets only miss the cap, else a lift to log; nil once ranked.
    public static func hint(_ rank: MuscleRank) -> String? {
        if rank.best != nil { return nil }
        if let cap = rank.overCap { return "Log \(cap) reps or fewer" }
        return hints[rank.muscle]
    }

    private static let hints: [Muscle: String] = [
        .chest: "Log a bench press", .back: "Log a row or pulldown", .shoulders: "Log an overhead press",
        .arms: "Log a curl or pushdown", .legs: "Log a squat or leg press",
    ]

    /// Epley's estimate; beyond a lift's rep cap it overstates strength, so those sets don't rank.
    static func oneRepMax(_ kg: Double, _ reps: Int) -> Double { reps == 1 ? kg : kg * (1 + Double(reps) / 30) }

    /// Position on the ladder: 0–1 is Starter, 1–2 Novice, …, 4 or more Elite.
    static func ladder(_ ratio: Double, _ at: [Double]) -> Double {
        if ratio < at[0] { return ratio / at[0] }
        for i in 1..<at.count where ratio < at[i] { return Double(i) + (ratio - at[i - 1]) / (at[i] - at[i - 1]) }
        return Double(at.count)
    }

    /// The lift a name ranks on, with its standard, groups and load rules; nil when it never ranks.
    static func ranked(_ name: String, choices: [String: String]) -> (lift: Lift, at: [Double], groups: [Muscle], oneSided: Bool, sign: Double, scale: Double, side: Double)? {
        guard let found = LiftTable.ranking(for: name, choices: choices), let at = found.lift.at else { return nil }
        let groups = found.groups.compactMap(Muscle.init(rawValue:))
        guard !groups.isEmpty else { return nil }
        let load = LiftTable.load(for: found.lift, name: name)
        return (found.lift, at, groups, load.oneSided, load.sign, load.scale, load.side)
    }
}

/// An exercise logged (one per name key): the groups it counts toward now and on its own, whether the user moved it,
/// and whether its name is known (the website's countedNames).
public struct CountedName: Equatable, Sendable {
    public let key: String
    public let name: String
    public let groups: [String]
    public let auto: [String]
    public let chosen: Bool
    public let known: Bool
}

extension Array where Element == Session {
    public func countedNames(choices: [String: String] = [:]) -> [CountedName] {
        var names: [String: String] = [:]
        for session in self { for exercise in session.exercises { names[LiftTable.nameKey(exercise.name)] = exercise.name } }
        return names.map { key, name in
            CountedName(key: key, name: name, groups: LiftTable.ranking(for: name, choices: choices)?.groups ?? [],
                               auto: LiftTable.ranking(for: name)?.groups ?? [], chosen: LiftTable.choice(for: name, choices: choices) != nil,
                               known: LiftTable.detect(name).known)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

public struct MuscleRank: Equatable, Sendable {
    public let muscle: Muscle
    /// Index into Ranks.names.
    public let rank: Int
    /// 0–1 of the way to the next rank (1 at Elite).
    public let progress: Double
    public let best: (exercise: String, lift: String, kg: Double, reps: Int, kind: LoadKind)?
    /// The weight that reaches the next rank on that lift at the same reps (none at Elite).
    public let next: (kg: Double, reps: Int)?
    /// Unranked only because every usable set passed its lift's rep cap: the lowest cap passed.
    public var overCap: Int? = nil

    public var name: String { Ranks.names[rank] }

    public static func == (a: MuscleRank, b: MuscleRank) -> Bool {
        a.muscle == b.muscle && a.rank == b.rank && a.progress == b.progress && a.best?.exercise == b.best?.exercise
            && a.best?.kg == b.best?.kg && a.best?.kind == b.best?.kind && a.next?.kg == b.next?.kg && a.overCap == b.overCap
    }
}

extension Array where Element == Session {
    /// Each muscle group's rank from its strongest ranked lift, relative to bodyweight (kg), with the user's
    /// "counts as" choices (Settings.lifts).
    public func muscleRanks(bodyweight: Double, choices: [String: String] = [:]) -> [MuscleRank] {
        typealias Top = (score: Double, at: [Double], base: Double, sign: Double, scale: Double, sides: Double,
                         best: (exercise: String, lift: String, kg: Double, reps: Int, kind: LoadKind))
        var best: [Muscle: Top] = [:], overCap: [Muscle: Int] = [:]
        // Every bar is read at this bodyweight, so the position, the progress and the next-rank weight all agree.
        let bars = Ranks.barScale(bodyweight)
        // Each name is read once: the same exercise repeats across workouts.
        var names: [String: (lift: Lift, at: [Double], groups: [Muscle], oneSided: Bool, sign: Double, scale: Double, side: Double)?] = [:]
        for session in self { for exercise in session.exercises {
            if names[exercise.name] == nil { names[exercise.name] = .some(Ranks.ranked(exercise.name, choices: choices)) }
            guard let found = names[exercise.name] ?? nil else { continue }
            let lift = found.lift, at = found.at.map { $0 * bars }
            let base = (lift.bodyweight ?? 0) * bodyweight
            // Bodyweight lifts keep a higher cap, added weight or assistance included: it is the lift that decides.
            let cap = lift.bodyweight != nil ? LiftTable.file.bodyweightMaxReps : LiftTable.file.maxReps
            for set in exercise.sets {
                guard set.done, let kg = set.kg, let reps = set.reps, reps > 0, lift.bodyweight != nil || kg > 0 else { continue }
                // Scores compare across lifts by how far through the ladder of their own standards they are.
                let sides = lift.perSide != true && (set.side != nil || found.oneSided) ? found.side : 1
                let load = (base + found.sign * kg * found.scale) * sides
                guard load > 0 else { continue }
                if reps > cap { for group in found.groups { overCap[group] = Swift.min(cap, overCap[group] ?? cap) }; continue }
                let score = Ranks.ladder(Ranks.oneRepMax(load, reps) / bodyweight, at)
                // A full-body lift counts toward each of its groups.
                for group in found.groups where score > (best[group]?.score ?? -1) {
                    let kind: LoadKind = lift.bodyweight == nil ? .weight : found.sign < 0 ? .assisted : .added
                    best[group] = (score, at, base, found.sign, found.scale, sides, (exercise.name, lift.name, kg, reps, kind))
                }
            }
        } }
        return Muscle.allCases.map { muscle in
            guard let top = best[muscle] else { return MuscleRank(muscle: muscle, rank: 0, progress: 0, best: nil, next: nil, overCap: overCap[muscle]) }
            let rank = Swift.max(0, Swift.min(Ranks.names.count - 1, Int(top.score.rounded(.down))))
            let elite = rank == Ranks.names.count - 1
            return MuscleRank(muscle: muscle, rank: rank, progress: elite ? 1 : top.score - Double(rank), best: top.best,
                              next: elite ? nil : Self.nextWeight(top.at[rank], top: (top.base, top.sign, top.scale, top.sides), reps: top.best.reps, bodyweight: bodyweight))
        }
    }

    /// The weight that reaches the next rank at the same reps, to the next 0.5 kg so lifting it really does: more weight,
    /// or less assistance (none when even bodyweight alone falls short; the next step is then added weight).
    static func nextWeight(_ target: Double, top: (base: Double, sign: Double, scale: Double, sides: Double), reps: Int, bodyweight: Double) -> (kg: Double, reps: Int)? {
        let perSide = target * bodyweight / Ranks.oneRepMax(1, reps) / top.sides
        let kg = top.sign * (perSide - top.base) / top.scale
        if top.sign > 0 { return ((kg * 2).rounded(.up) / 2, reps) }
        return kg < 0 ? nil : ((kg * 2).rounded(.down) / 2, reps)
    }
}
