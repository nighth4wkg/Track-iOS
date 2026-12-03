import Foundation

/// Track's limits on training data, the website's (lib/data-limits.ts): what a saved copy may hold, what typing keeps,
/// and what the fields and messages say. Weights are in kg.
public enum Limits {
    public static let kg = 5000.0
    public static let reps = 1000
    /// Reps in reserve, 0 to 9: one digit, so any digit typed is the whole number (the website's).
    public static let rir = 9
    public static let name = 100
    public static let notes = 500
    /// Sets in one exercise.
    public static let sets = 100
    /// Exercises in one workout or split, splits, and workouts in the history.
    public static let exercises = 200, splits = 100, sessions = 5000
    public static let bodyweight = 20.0...400.0
    public static let restSeconds = 15...600
    public static let weeklyGoal = 1...7
    /// Exercise names given a "counts as" choice on Rank.
    public static let liftChoices = 500
    /// A choice's key (LiftTable.nameKey) in UTF-16 units, as the website counts: splitting accents and Hangul apart can
    /// make it a few times longer than the name itself.
    public static let liftKey = 1000
    public static let poundsPerKilogram = 2.2046226218

    /// A kg range as the whole numbers it allows in the unit, as the website writes it: "0 to 5,000 kg",
    /// "45 to 881 lb" (44 lb is under 20 kg).
    public static func wholeRange(_ range: ClosedRange<Double>, _ unit: Settings.Unit) -> String {
        let factor = unit == .lb ? poundsPerKilogram : 1
        return "\(grouped(Int((range.lowerBound * factor).rounded(.up)))) to \(grouped(Int((range.upperBound * factor).rounded(.down)))) \(unit.rawValue)"
    }

    /// "1,000", in English whatever the phone's region (the website's wording).
    public static func grouped(_ value: Int) -> String {
        let format = NumberFormatter()
        format.numberStyle = .decimal
        format.locale = Locale(identifier: "en_US")
        return format.string(from: NSNumber(value: value)) ?? String(value)
    }

    /// From six digits a total tile writes "123K": the exact number no longer fits its column (the PWA's COMPACT_FROM).
    static let compactFrom = 100_000.0
}

/// A total weight in the unit, whole, grouped: "10,805"; `compact` from Limits.compactFrom on: "123K", "1.3M"
/// (English Intl compact: two significant digits at least, halves away from zero, as the PWA's total()).
public func weight(_ kg: Double, _ unit: Settings.Unit, compact: Bool = false) -> String {
    let n = (kg * (unit == .lb ? Limits.poundsPerKilogram : 1)).rounded()
    guard compact, n >= Limits.compactFrom else { return Limits.grouped(Int(n)) }
    var shown = n, suffix = ""
    for (size, name) in [(1e3, "K"), (1e6, "M"), (1e9, "B"), (1e12, "T")] where suffix.isEmpty || shown >= 1000 {
        let value: Double = n / size
        (shown, suffix) = (value < 10 ? (value * 10).rounded() / 10 : value.rounded(), name)
    }
    return (shown == shown.rounded() ? String(Int(shown)) : String(shown)) + suffix
}
