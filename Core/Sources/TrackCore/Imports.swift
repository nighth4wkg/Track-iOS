import Foundation

/// Adding to the history without changing what's here: an import's workouts, and a backup's (Restore's Add). The
/// website's lib/csv-import.ts addImported and lib/backup.ts.
public enum Imports {
    /// The apps whose exports import, each removable as a whole in Settings › Data.
    public static let apps = ["Strong", "Hevy"]

    /// A minute in ms.
    private static let minute = 60_000

    /// A workout's start minute and name: the same workout, however it arrived.
    static func key(_ session: Session) -> String { key(session.startedAt, session.name) }
    static func key(_ startedAt: Int, _ name: String) -> String {
        "\(startedAt / minute)|\(name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
    }

    /// The history with an import's workouts added, skipping any already here, newest first.
    public static func added(_ sessions: [Session], _ imported: [Session]) -> [Session] {
        let known = Set(sessions.map(key))
        let fresh = imported.filter { !known.contains(key($0)) }.prefix(max(0, Limits.sessions - sessions.count))
        return (sessions + fresh).sorted { ($0.finishedAt ?? $0.startedAt) > ($1.finishedAt ?? $1.startedAt) }
    }

    /// A backup added to the data here, which all stays: its workouts that aren't here (by start and name, or by id)
    /// and its splits whose id and name aren't here. Settings, a workout in progress and the rest timer stay this
    /// device's. An achievement earned on both keeps its first award.
    public static func adding(_ backup: Training, to here: Training) -> Training {
        let ids = Set((here.splits.map(\.id)) + (here.sessions + (here.active.map { [$0] } ?? [])).map(\.id))
        let taken = { (name: String) in here.splits.contains { $0.name.caseInsensitiveCompare(name.trimmingCharacters(in: .whitespaces)) == .orderedSame } }
        let splits = Array((here.splits + backup.splits.filter { !ids.contains($0.id) && !taken($0.name) }).prefix(Limits.splits))
        // A workout whose split stayed out takes this device's split of that name, so "last time" finds it.
        let named = { (id: String) in backup.splits.first { $0.id == id }.flatMap { old in
            splits.first { $0.name.compare(old.name.trimmingCharacters(in: .whitespaces), options: .caseInsensitive) == .orderedSame }?.id } }
        var next = here
        next.splits = splits
        next.sessions = added(here.sessions, backup.sessions.filter { !ids.contains($0.id) }.map { session in
            var session = session
            if !splits.contains(where: { $0.id == session.splitId }) { session.splitId = named(session.splitId) ?? session.splitId }
            return session
        })
        var seen = Set<String>()
        for index in next.sessions.indices {
            next.sessions[index].questAwards = next.sessions[index].questAwards.map { $0.filter { seen.insert($0.questId).inserted } }
        }
        return next
    }
}
