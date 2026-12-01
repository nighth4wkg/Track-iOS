import Foundation

// The picker's search and order (app/exerciseSearch.ts, lib/exercise-ranking.ts, app/exerciseCatalog.ts).

public enum ExerciseSearch {
    /// Common lifts from StrengthLog's most-logged data: next after your own use.
    static let popular = ["Bench press", "Back squat", "Deadlift", "Lat pulldown", "Overhead press", "Barbell row", "Leg press",
                          "Leg extension", "Dumbbell lateral raise", "Barbell curl", "Triceps pushdown", "Hip thrust"]
    private static let popularRank = Dictionary(popular.enumerated().map { (exerciseKey($1), $0) }) { a, _ in a }

    /// How much each exercise is used (by exerciseKey): one for each split it's in, and for each workout its done sets + 2.
    public static func usage(splits: [Split], sessions: [Session]) -> [String: Int] {
        var scores: [String: Int] = [:]
        for exercise in splits.flatMap(\.exercises) { scores[exerciseKey(exercise.name), default: 0] += 1 }
        for exercise in sessions.flatMap(\.exercises) { scores[exerciseKey(exercise.name), default: 0] += exercise.sets.filter(\.done).count + 2 }
        return scores
    }

    /// The catalog with your own names in it, one per name however it's written. A later one wins: the catalog's, then
    /// your workouts' oldest to newest, then your splits'.
    public static func library(_ catalog: [String], splits: [Split], sessions: [Session]) -> [String] {
        var order: [String] = [], names: [String: String] = [:]
        for name in catalog + sessions.reversed().flatMap({ $0.exercises.map(\.name) }) + splits.flatMap({ $0.exercises.map(\.name) }) {
            let key = exerciseKey(name)
            if names[key] == nil { order.append(key) }
            names[key] = name
        }
        return order.map { names[$0]! }
    }

    /// `names` in order for a search: the exact name first; then names it fully matches, the ones you use first; then
    /// typos and fragments, closest first. Ties go to the popular lifts, then the alphabet.
    public static func ranked(_ names: [String], _ query: String, usage: [String: Int]) -> [String] {
        let searching = !query.trimmingCharacters(in: .whitespaces).isEmpty, exact = exerciseKey(query)
        let prepared = searching ? Query(query) : nil
        return names.compactMap { name -> (name: String, score: Double, group: Int, used: Int, popular: Int)? in
            let key = exerciseKey(name)
            guard let found = prepared.map({ match(name, $0) }) ?? (0, true) else { return nil }
            return (name, found.score, key == exact ? 0 : found.strong ? 1 : 2, usage[key] ?? 0, popularRank[key] ?? 1000)
        }
        .sorted { a, b in
            if a.group != b.group { return a.group < b.group }
            let byScore = a.score != b.score ? a.score < b.score : nil, byUse = a.used != b.used ? a.used > b.used : nil
            if let first = a.group == 2 ? byScore ?? byUse : byUse ?? byScore { return first }
            if a.popular != b.popular { return a.popular < b.popular }
            return a.name.localizedCompare(b.name) == .orderedAscending
        }
        .map(\.name)
    }

    private struct Query {
        let raw: String, options: [[String]], compacts: [String]
        init(_ input: String) {
            raw = input.trimmingCharacters(in: .whitespaces).lowercased()
            options = [LiftTable.nameKey(input), LiftTable.matchKey(input)].map { $0.split(separator: " ").map(String.init) }
            compacts = options.map { $0.joined() }
        }
    }

    private struct Name { let raw: String, words: [String], tails: [String] }
    private static let names = Memo<Name>()
    /// A name's words as written and as the lift table reads them, and its words joined from each word on, so
    /// "legpress" finds "Horizontal leg press" but "chin" not "machine".
    private static func prepare(_ name: String) -> Name {
        names.value(name) {
            let words = LiftTable.nameKey(name).split(separator: " ").map(String.init)
            var all: [String] = []
            for word in words + LiftTable.matchKey(name).split(separator: " ").map(String.init) where !all.contains(word) { all.append(word) }
            return Name(raw: name.lowercased(), words: all, tails: words.indices.map { words[$0...].joined() })
        }
    }

    /// How well `name` matches (lower is better), or nil. `strong`: the name starts with it, or every word of it is a
    /// word of the name or the start of one; the rest are typos and fragments.
    private static func match(_ name: String, _ query: Query) -> (score: Double, strong: Bool)? {
        guard let compact = query.compacts.first, !compact.isEmpty else { return nil }
        let prepared = prepare(name), whole = prepared.tails.first ?? ""
        if prepared.raw.hasPrefix(query.raw) { return (0, true) }
        if query.compacts.contains(where: { whole.hasPrefix($0) }) { return (1, true) }
        var best: (score: Double, strong: Bool) = (.infinity, false)
        for words in query.options {
            let scores = words.map { word in prepared.words.map { token(word, $0) }.min() ?? .infinity }
            let score = 2 + scores.reduce(0, +) / 10
            if score < best.score { best = (score, scores.allSatisfy { $0 <= 1 }) }
        }
        if best.score.isFinite { return best }
        if prepared.tails.contains(where: { tail in query.compacts.contains { tail.hasPrefix($0) } }) { return (3, false) }
        let tolerance = compact.count >= 9 ? 2 : compact.count >= 5 ? 1 : 0
        if tolerance > 0, abs(whole.count - compact.count) <= tolerance, distance(whole, compact) <= tolerance { return (4, false) }
        let skeleton = skeleton(compact)
        if skeleton.count >= 4, Self.skeleton(whole) == skeleton { return (4.3, false) }
        // Last, a muscle's name ("chest", "hams"): each word of 3+ letters a word of the name or the start of its muscle.
        let lift = LiftTable.detect(name).lift, muscles = lift.map { ([$0.part] + $0.groups).map { $0.lowercased() } } ?? []
        return query.options[0].allSatisfy { word in prepared.words.contains { $0.hasPrefix(word) } || (word.count >= 3 && muscles.contains { $0.hasPrefix(word) }) }
            ? (5, false) : nil
    }

    private static func token(_ query: String, _ candidate: String) -> Double {
        if candidate == query { return 0 }
        if candidate.hasPrefix(query) { return 1 }
        if query.count < 4 { return .infinity }
        let tolerance = query.count >= 8 ? 2 : 1
        if abs(candidate.count - query.count) <= tolerance, distance(candidate, query) <= tolerance { return 3 }
        let skeleton = skeleton(query)
        return skeleton.count >= 4 && Self.skeleton(candidate) == skeleton ? 3.4 : .infinity
    }

    private static func skeleton(_ value: String) -> String {
        guard value.count > 2, let first = value.first else { return value }
        return String(first) + value.dropFirst().filter { !"aeiou".contains($0) }
    }

    /// Edits between two words, a swap of neighbours counting as one.
    static func distance(_ left: String, _ right: String) -> Int {
        let a = Array(left), b = Array(right)
        var before: [Int] = [], previous = Array(0...b.count)
        for i in a.indices {
            var current = [i + 1]
            for j in b.indices {
                var value = min(current[j] + 1, previous[j + 1] + 1, previous[j] + (a[i] == b[j] ? 0 : 1))
                if i > 0, j > 0, a[i] == b[j - 1], a[i - 1] == b[j] { value = min(value, before[j - 1] + 1) }
                current.append(value)
            }
            (before, previous) = (previous, current)
        }
        return previous[b.count]
    }
}
