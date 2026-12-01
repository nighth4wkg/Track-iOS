import Foundation

/// Workout history from a Strong or Hevy CSV export, as Track sessions: the website's lib/csv-import.ts and
/// csv-time.ts, where the formats (checked against real exports) are written down. It only ever adds: workouts already
/// in Track (same start minute and name) are skipped. Neither app has a column for a one-arm set's side.
public struct CsvImport: Sendable {
    public var app: String
    /// New workouts, newest first, ready to add.
    public var sessions: [Session]
    /// Already in Track; past Track's limit; rows that couldn't be read; workouts Track can't store as read.
    public var skipped = 0, capped = 0, bad = 0, failed = 0
    public var sets = 0
    /// The unit the weights were read in when the file doesn't name it (an older Strong's plain "Weight"), so it can be
    /// asked; nil when the file names it.
    public var unit: Settings.Unit?
    /// The first and last workout's start.
    public var range = (first: 0, last: 0)
    /// Each exercise name in the new workouts, most sets first, and the Track exercise it is saved as (nil: its own).
    public var names: [(name: String, sets: Int, to: String?)] = []

    /// Sets without an RPE are saved as this many reps in reserve: none, taken to failure (owner: no RPE = failure).
    public static let defaultRir = 0
    /// The name a workout with an empty title imports under.
    static let untitled = "Workout"

    /// Reads a Strong or Hevy export against what Track has. `unit` is for weights in a file that doesn't name its
    /// unit. Throws an easy message when the file isn't one of them or has no workouts.
    public init(_ text: String, existing: Training, unit: Settings.Unit, library: [String] = []) throws {
        let all = Self.rows(text)
        guard let head = all.first else { throw TrainingError.problem("This file is empty.") }
        let rows = all.dropFirst()
        // A comma file with decimal points: a comma inside a number is a thousands mark.
        let thousands = Self.delimiter(of: text.drop { $0.isWhitespace }) == ","
            && rows.contains { $0.contains { Self.find("^[0-9]+\\.[0-9]+$", $0.trimmingCharacters(in: .whitespaces)) != nil } }
        let number = { (value: String) in Self.number(value, thousands: thousands) }
        let names = head.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        let column = { (options: [String]) in options.lazy.compactMap { names.firstIndex(of: $0) }.first ?? -1 }
        let hevy = column(["exercise_title"]) >= 0
        app = hevy ? "Hevy" : "Strong"
        let time = column(hevy ? ["start_time"] : ["date"]), end = hevy ? column(["end_time"]) : -1
        let workoutAt = column(hevy ? ["title"] : ["workout name"]), exerciseAt = column(hevy ? ["exercise_title"] : ["exercise name"])
        let kindAt = column(hevy ? ["set_type"] : ["set order"]), kgAt = column(hevy ? ["weight_kg"] : ["weight (kg)"])
        let lbAt = column(hevy ? ["weight_lbs", "weight_lb"] : ["weight (lbs)", "weight (lb)"])
        let weightAt = hevy ? -1 : column(["weight"]), unitAt = hevy ? -1 : column(["weight unit", "unit"])
        let repsAt = column(["reps"]), rpeAt = column(["rpe"]), numberAt = hevy ? -1 : column(["workout #"])
        let durationAt = hevy ? -1 : column(["duration (sec)", "duration", "workout duration"])
        guard time >= 0, workoutAt >= 0, exerciseAt >= 0, repsAt >= 0, kgAt >= 0 || lbAt >= 0 || weightAt >= 0 else {
            throw TrainingError.problem("Not supported yet.")
        }

        struct Draft { var name: String; var startedAt: Int; var finishedAt: Int; var order: [String] = []; var exercises: [String: (name: String, sets: [TrainingSet])] = [:] }
        var drafts: [String: Draft] = [:], order: [String] = []
        var undated = 0
        for row in rows {
            let cell = { (index: Int) in index >= 0 && index < row.count ? row[index].trimmingCharacters(in: .whitespacesAndNewlines) : "" }
            let kind = cell(kindAt).lowercased()
            // Rest timer and note rows are Strong's own bookkeeping, warm-ups aren't working sets.
            if ["rest timer", "note", "w", "warmup", "warm-up"].contains(kind) { continue }
            let startedAt = Self.time(cell(time)), exercise = Self.clip(cell(exerciseAt))
            let workout = Self.clip(cell(workoutAt)).isEmpty ? Self.untitled : Self.clip(cell(workoutAt))
            let reps = number(cell(repsAt))
            let pounds = lbAt >= 0 ? number(cell(lbAt)) : nil, plain = weightAt >= 0 ? number(cell(weightAt)) : nil
            let plainUnit: Settings.Unit = Self.find("^lbs?$", cell(unitAt).lowercased()) != nil ? .lb : Self.find("^kgs?$", cell(unitAt).lowercased()) != nil ? .kg : unit
            let kg: Double? = kgAt >= 0 && !cell(kgAt).isEmpty ? number(cell(kgAt)) : pounds.map { $0 / Limits.poundsPerKilogram }
                ?? plain.map { plainUnit == .lb ? $0 / Limits.poundsPerKilogram : $0 } ?? 0
            if startedAt == nil { undated += 1 }
            guard let startedAt, !exercise.isEmpty, let kg else { bad += 1; continue }
            // A set without reps (a cardio or timed row, or one left empty) isn't a lifting set.
            guard let reps, reps > 0, reps == reps.rounded(), reps <= Double(Limits.reps), kg <= Limits.kg else { continue }
            let rir = number(cell(rpeAt)).flatMap { $0 > 10 ? nil : min(Limits.rir, max(0, Int((10 - $0).rounded()))) } ?? Self.defaultRir
            let id = numberAt >= 0 && !cell(numberAt).isEmpty ? "#\(cell(numberAt))" : Imports.key(startedAt, workout)
            if drafts[id] == nil {
                let ended = Self.time(cell(end)), seconds = durationAt >= 0 ? Self.duration(cell(durationAt)) : nil
                let finishedAt = ended.flatMap { $0 >= startedAt ? $0 : nil } ?? seconds.map { startedAt + $0 * 1000 } ?? startedAt
                drafts[id] = Draft(name: workout, startedAt: startedAt, finishedAt: finishedAt)
                order.append(id)
            }
            let named = exercise.lowercased()
            if drafts[id]!.exercises[named] == nil { drafts[id]!.exercises[named] = (exercise, []); drafts[id]!.order.append(named) }
            drafts[id]!.exercises[named]!.sets.append(TrainingSet(kg: (kg * 100).rounded() / 100, reps: Int(reps), rir: rir, done: true))
        }

        var known = Set(existing.sessions.map(Imports.key))
        var splits: [String: String] = [:]
        for split in existing.splits { splits[split.name.trimmingCharacters(in: .whitespaces).lowercased()] = split.id }
        let room = max(0, Limits.sessions - existing.sessions.count)
        sessions = []
        for draft in order.compactMap({ drafts[$0] }).sorted(by: { $0.startedAt > $1.startedAt }) {
            guard known.insert(Imports.key(draft.startedAt, draft.name)).inserted else { skipped += 1; continue }
            let exercises = draft.order.compactMap { draft.exercises[$0] }.filter { !$0.sets.isEmpty }.prefix(Limits.exercises)
                .map { Exercise(name: $0.name, sets: Array($0.sets.prefix(Limits.sets))) }
            if exercises.isEmpty { continue }
            if sessions.count >= room { capped += 1; continue }
            var session = Session(name: draft.name, exercises: Array(exercises), splitId: splits[draft.name.lowercased()] ?? "imported:\(draft.name)",
                                  startedAt: draft.startedAt, finishedAt: draft.finishedAt)
            session.from = app
            var probe = Training()
            probe.sessions = [session]
            if probe.isValid { sessions.append(session) } else { failed += 1 }
        }
        if sessions.isEmpty && skipped == 0 {
            throw TrainingError.problem(undated > 0 && drafts.isEmpty ? "Can’t read the dates in this \(app) file." : "No workouts found in this \(app) file.")
        }
        let times = sessions.map(\.startedAt)
        var counts: [String: Int] = [:], countOrder: [String] = []
        for exercise in sessions.flatMap(\.exercises) {
            if counts[exercise.name] == nil { countOrder.append(exercise.name) }
            counts[exercise.name, default: 0] += exercise.sets.count
        }
        sets = counts.values.reduce(0, +)
        self.unit = weightAt >= 0 && kgAt < 0 && lbAt < 0 && unitAt < 0 ? unit : nil
        range = (times.min() ?? 0, times.max() ?? 0)
        let match = Self.matcher(library)
        self.names = countOrder.sorted { counts[$0]! > counts[$1]! }.map { (name: $0, sets: counts[$0]!, to: match($0)) }
    }

    /// The workouts with each exercise saved under its name's Track exercise (`to`: the file's name to Track's; absent
    /// keeps it); two names that become one in a workout become one exercise.
    public static func named(_ sessions: [Session], _ to: [String: String]) -> [Session] {
        sessions.map { session in
            var order: [String] = [], merged: [String: Exercise] = [:]
            for exercise in session.exercises {
                let name = to[exercise.name] ?? exercise.name, key = name.lowercased()
                if let same = merged[key] { merged[key]!.sets = Array((same.sets + exercise.sets).prefix(Limits.sets)) } else {
                    var renamed = exercise
                    renamed.name = name
                    merged[key] = renamed
                    order.append(key)
                }
            }
            var session = session
            session.exercises = order.map { merged[$0]! }
            return session
        }
    }

    /// Finds the Track exercise a file's name is: the same name, or Strong and Hevy's "Bench Press (Barbell)" as "Barbell
    /// bench press" (where the gear doesn't make it another lift). Failing that, the one name of the same lift made only
    /// of the file name's words and the lift's own, the fullest one. Last, a bare lift name with gear that fits is its
    /// lift's default ("Squat (Barbell)": Back squat). `library`: Track's names, later ones winning. nil: kept as its own.
    public static func matcher(_ library: [String]) -> (String) -> String? {
        var known: [String: String] = [:]
        for track in library { known[exerciseKey(track)] = track }
        let liftOf = { (name: String) -> String? in
            switch LiftTable.detect(name) { case .lift(let lift): lift.id; case .ignore: "ignore"; case .unknown: nil }
        }
        let words = { (name: String) in LiftTable.matchKey(name).split(separator: " ").map(String.init) }
        var byLift: [String: [String]]?
        func plain(_ name: String) -> String? {
            guard let found = LiftTable.detect(name).lift else { return nil }
            if byLift == nil { byLift = Dictionary(grouping: library) { liftOf($0) ?? "" } }
            let given = Set(words(name) + words(found.name))
            var fits: [String] = []
            for track in (byLift![found.id] ?? []).map({ known[exerciseKey($0)]! }) where !fits.contains(track) && words(track).allSatisfy(given.contains) {
                fits.append(track)
            }
            // Several (Cable row, Seated cable row): the one holding all the others' words, or none.
            guard let most = fits.sorted(by: { words($0).count > words($1).count }).first else { return nil }
            let all = Set(words(most))
            return fits.allSatisfy { words($0).allSatisfy(all.contains) } ? most : nil
        }
        func bare(_ name: String, _ base: String, _ gear: String?) -> String? {
            let stem = { (text: String) in LiftTable.matchKey(text).hasSuffix("s") ? String(LiftTable.matchKey(text).dropLast()) : LiftTable.matchKey(text) }
            guard let found = LiftTable.detect(name).lift, let standard = found.defaultName, stem(base) == stem(found.name) else { return nil }
            let track = LiftTable.matchKey(standard), trackWords = words(standard)
            // A barbell is what a default without other gear means (Back squat); any other gear must be in its name.
            let fits = gear.map { gear in
                words(gear).allSatisfy(trackWords.contains)
                    || (LiftTable.matchKey(gear) == "barbell" && !LiftTable.matches(LiftTable.gear["machine"], track) && !LiftTable.matches(LiftTable.gear["pair"], track))
            } ?? true
            return fits ? known[exerciseKey(standard)] : nil
        }
        return { name in
            if let same = known[exerciseKey(name)] { return same }
            let parts = find("^(.+?)\\s*\\(([^)]+)\\)$", name.trimmingCharacters(in: .whitespaces))
            if let parts, let base = parts[1], let gear = parts[2] {
                for option in ["\(gear) \(base)", "\(base) \(gear)", base] {
                    if let track = known[exerciseKey(option)], liftOf(track) == liftOf(name) { return track }
                }
            }
            return plain(name) ?? bare(name, parts?[1] ?? name, parts?[2])
        }
    }

    // MARK: Reading the file

    /// Rows and fields: quoted fields may hold the delimiter, quotes ("") and line breaks. The delimiter is whichever of
    /// comma or semicolon the header line has more of.
    static func rows(_ text: String) -> [[String]] {
        let body = text.hasPrefix("\u{FEFF}") ? text.dropFirst() : Substring(text)
        let delimiter = delimiter(of: body).unicodeScalars.first!
        let chars = Array(body.unicodeScalars)
        var rows: [[String]] = [], row: [String] = [], field = String.UnicodeScalarView(), quoted = false
        var i = 0
        while i < chars.count {
            let char = chars[i]
            if quoted {
                if char == "\"" && i + 1 < chars.count && chars[i + 1] == "\"" { field.append("\""); i += 1 } else if char == "\"" { quoted = false } else { field.append(char) }
            } else if char == "\"" { quoted = true } else if char == delimiter { row.append(String(field)); field = .init() } else if char == "\n" || char == "\r" {
                if char == "\r" && i + 1 < chars.count && chars[i + 1] == "\n" { i += 1 }
                row.append(String(field)); rows.append(row); row = []; field = .init()
            } else { field.append(char) }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty { row.append(String(field)); rows.append(row) }
        return rows.filter { $0.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
    }

    static func delimiter(of text: Substring) -> String {
        let line = text.prefix { $0 != "\n" && $0 != "\r" && $0 != "\r\n" }
        let header = String(line).replacingOccurrences(of: "\"[^\"]*\"", with: "", options: .regularExpression)
        return header.filter { $0 == ";" }.count > header.filter { $0 == "," }.count ? ";" : ","
    }

    /// Seconds from "1h 5m", "45m", "30s" or a plain number of seconds; nil when unreadable.
    static func duration(_ value: String) -> Int? {
        let text = value.trimmingCharacters(in: .whitespaces)
        if find("^[0-9]+$", text) != nil { return Int(text) }
        guard !text.isEmpty, let parts = find("^(?:([0-9]+)\\s*h)?\\s*(?:([0-9]+)\\s*m(?:in)?)?\\s*(?:([0-9]+)\\s*s)?$", text, caseless: true) else { return nil }
        let part = { (index: Int) in parts[index].flatMap { Int($0) } ?? 0 }
        return part(1) * 3600 + part(2) * 60 + part(3)
    }

    /// A number written with a decimal point or a decimal comma; nil when empty or not a number. With `thousands` (a
    /// comma file whose numbers use a decimal point) "1,234.5" is 1234.5; otherwise "1,25" is 1.25.
    static func number(_ value: String, thousands: Bool = false) -> Double? {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        var text = trimmed
        if thousands && find("^[0-9]{1,3}(?:,[0-9]{3})+(?:\\.[0-9]+)?$", trimmed) != nil { text = trimmed.replacingOccurrences(of: ",", with: "") } else if let comma = text.firstIndex(of: ",") { text.replaceSubrange(comma...comma, with: ".") }
        return find("^[0-9]+(?:\\.[0-9]+)?$|^\\.[0-9]+$", text) != nil ? Double(text) : nil
    }

    static func clip(_ name: String) -> String {
        String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Limits.name)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The pattern's capture groups in `text` (0 is the whole match), or nil when it doesn't match.
    static func find(_ pattern: String, _ text: String, caseless: Bool = false) -> [String?]? {
        let regex = try! NSRegularExpression(pattern: pattern, options: caseless ? [.caseInsensitive] : [])
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } }
    }

    static func all(_ pattern: String, _ text: String) -> [String] {
        let regex = try! NSRegularExpression(pattern: pattern)
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }

    // MARK: Times as Strong and Hevy write them

    /// The languages Hevy writes its exports in.
    static let hevyLocales = ["en", "de", "es", "fr", "it", "ja", "ko", "pt", "pt-BR", "ru", "tr", "zh-CN", "zh-TW"]
    private static let english = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    /// Lowercase, without accents or dots, so "janv.", "Mär" and "Ağu" match how the formatter spells them.
    static func plain(_ word: String) -> String {
        word.decomposedStringWithCanonicalMapping.unicodeScalars.filter { !$0.properties.isDiacritic && $0.properties.generalCategory != .nonspacingMark }
            .map(String.init).joined().replacingOccurrences(of: ".", with: "").lowercased()
    }

    /// Each month name (short and long, as written in a date) and day period ("pm 8", "晚上 8") in Hevy's languages, to
    /// its month or hour; nil when two languages spell it differently. Built from the system's formats, so no language
    /// is typed in by hand.
    static let localNames: (months: [String: Int?], periods: [String: Int?]) = {
        var months: [String: Int?] = [:], periods: [String: Int?] = [:]
        func add(_ map: inout [String: Int?], _ key: String, _ value: Int) { map[key] = map[key].map { $0 == value ? value : nil } ?? value }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        for id in hevyLocales {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: id)
            for (m, word) in (formatter.shortMonthSymbols + formatter.monthSymbols).enumerated() where find("[0-9]", word) == nil { add(&months, plain(word), m % 12) }
            formatter.dateStyle = .none
            formatter.timeStyle = .short
            for hour in 0..<24 {
                let text = formatter.string(from: calendar.date(from: DateComponents(year: 2000, month: 1, day: 1, hour: hour))!)
                let period = text.replacingOccurrences(of: "[0-9]+[:.][0-9]+", with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
                if !period.isEmpty, let shown = all("[0-9]+", text).first.flatMap({ Int($0) }) { add(&periods, "\(plain(period)) \(shown)", hour) }
            }
        }
        return (months, periods)
    }()

    /// [year, month (0-based), day, hour, minute, second] from a time in one of Hevy's languages; nil when unreadable.
    static func localized(_ text: String) -> [Int]? {
        guard let time = find("([0-9]{1,2}):([0-9]{2})(?::([0-9]{2}))?", text), let whole = time[0], let at = text.range(of: whole) else { return nil }
        let date = String(text[..<at.lowerBound]), after = String(text[at.upperBound...])
        var hour = Int(time[1]!)!
        // The day period sits just before the time ("오후 12:00", "中午12:00") or after it ("12:00 PM").
        let before = find("(\\p{L}+)\\s*$", date)?[1], next = find("^\\s*([\\p{L}.]+)", after)?[1]
        if let period = [before, next].lazy.compactMap({ $0.flatMap { localNames.periods["\(plain($0)) \(hour)"] ?? nil } }).first {
            hour = period
        } else if next != nil { return nil }
        let found = all("\\p{L}+", date).compactMap { localNames.months[plain($0)] }
        let numbers = all("[0-9]+", date)
        let ymd: [Int]
        if !found.isEmpty {
            // A month name ("ene", "янв."), the day and a 4-digit year.
            guard found.count == 1, let month = found[0], numbers.count == 2, let year = numbers.first(where: { $0.count == 4 }),
                  let day = numbers.first(where: { $0.count <= 2 }) else { return nil }
            ymd = [Int(year)!, month, Int(day)!]
        } else if numbers.count == 3 && numbers[0].count == 4 {
            ymd = [Int(numbers[0])!, Int(numbers[1])! - 1, Int(numbers[2])!]
        } else if numbers.count == 3 && numbers[2].count == 4 && find("^\\s*[0-9]{1,2}\\.[0-9]{1,2}\\.[0-9]{4}", date) != nil {
            // "20.01.2025": day, month, year.
            ymd = [Int(numbers[2])!, Int(numbers[1])! - 1, Int(numbers[0])!]
        } else { return nil }
        return ymd + [hour, Int(time[2]!)!, time[3].flatMap { Int($0) } ?? 0]
    }

    /// A local time in ms from "2024-03-01 18:30(:00)", "2024-03-01T18:30", "1 Mar 2024, 18:30" or Hevy's website in
    /// any of its languages; nil for anything else (Feb 30 or 25:00 too).
    static func time(_ value: String) -> Int? {
        let text = value.trimmingCharacters(in: .whitespaces)
        var parts: [Int]?
        if let iso = find("^([0-9]{4})-([0-9]{2})-([0-9]{2})[ T]([0-9]{1,2}):([0-9]{2})(?::([0-9]{2}))?$", text) {
            parts = [Int(iso[1]!)!, Int(iso[2]!)! - 1, Int(iso[3]!)!, Int(iso[4]!)!, Int(iso[5]!)!, iso[6].flatMap { Int($0) } ?? 0]
        }
        if let named = find("^([0-9]{1,2}) ([A-Za-z]{3})[a-z]* ([0-9]{4}),? ([0-9]{1,2}):([0-9]{2})(?::([0-9]{2}))?$", text),
           let month = english.firstIndex(of: named[2]!.lowercased()) {
            parts = [Int(named[3]!)!, month, Int(named[1]!)!, Int(named[4]!)!, Int(named[5]!)!, named[6].flatMap { Int($0) } ?? 0]
        }
        if parts == nil && !text.isEmpty { parts = localized(text) }
        guard let parts else { return nil }
        let calendar = Calendars.local
        guard let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1] + 1, day: parts[2], hour: parts[3], minute: parts[4], second: parts[5])) else { return nil }
        let back = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        guard back.year == parts[0], back.month == parts[1] + 1, back.day == parts[2], back.hour == parts[3], back.minute == parts[4] else { return nil }
        return Int((date.timeIntervalSince1970 * 1000).rounded())
    }
}
