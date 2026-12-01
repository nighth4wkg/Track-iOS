import XCTest
@testable import TrackCore

// The PWA's backup Add and addImported.
final class ImportsTests: XCTestCase {
    private func session(_ id: String, _ name: String, _ minute: Int, split: String = "s", quest: String? = nil) -> Session {
        var session = Session(id: id, name: name, exercises: [], splitId: split, startedAt: minute * 60_000, finishedAt: minute * 60_000 + 1)
        session.questAwards = quest.map { [QuestAward(questId: $0, earnedAt: 0, xp: 10)] }
        return session
    }

    func testAddKeepsHereAndTakesWhatIsNew() {
        var here = Training()
        here.splits = [Split(id: "s", name: "Push")]
        here.sessions = [session("a", "Push", 10, quest: "first")]
        var backup = Training()
        backup.splits = [Split(id: "t", name: "push"), Split(id: "u", name: "Legs")]
        backup.sessions = [session("a", "Push", 99), session("b", " push ", 10), session("c", "Push", 20, split: "t", quest: "first"),
                           session("d", "Legs", 5, split: "u")]
        let next = Imports.adding(backup, to: here)
        XCTAssertEqual(next.splits.map(\.name), ["Push", "Legs"], "a split named as one here stays out")
        XCTAssertEqual(next.sessions.map(\.id), ["c", "a", "d"], "same id or start minute and name skipped, newest first")
        XCTAssertEqual(next.sessions[0].splitId, "s", "its split stayed out: this device's of that name")
        XCTAssertEqual(next.sessions.map { $0.questAwards?.count ?? 0 }, [1, 0, 0], "an achievement keeps its first award")
    }
}
