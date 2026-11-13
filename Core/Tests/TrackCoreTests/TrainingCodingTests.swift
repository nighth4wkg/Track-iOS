import XCTest
@testable import TrackCore

/// The website's own saved data (Fixtures/web-state.json, checked by the website's schema when exported) must read
/// here and write back the same, so a copy can move between the iPhone and the website without losing anything.
final class TrainingCodingTests: XCTestCase {
    private func fixture() throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "web-state", withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    func testReadsTheWebsitesData() throws {
        let training = try TrainingFile.decode(fixture())
        XCTAssertEqual(training.sessions.count, 24)
        XCTAssertEqual(training.splits.count, 2)
        XCTAssertEqual(training.sessions[0].notes, "Felt strong")
        XCTAssertEqual(training.sessions[0].exercises[0].sets[0].side, .left)
        XCTAssertEqual(training.settings.logSets, .manual)
        XCTAssertEqual(training.settings.bodyweight, 72)
        XCTAssertNil(training.active?.finishedAt)
        XCTAssertNil(training.active?.exercises[0].sets[0].kg)
    }

    func testWritesBackTheSameJSON() throws {
        let original = try JSONSerialization.jsonObject(with: fixture()) as! NSDictionary
        let written = try JSONSerialization.jsonObject(with: TrainingFile.encode(TrainingFile.decode(fixture()))) as! NSDictionary
        XCTAssertEqual(written, original, "every key and null comes back exactly as the website wrote it")
    }

    func testRirOverTheLimitReadsAsTheLimit() throws {
        let json = Data(#"{"id":"a","kg":60,"reps":8,"rir":10,"done":true}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(TrainingSet.self, from: json).rir, Limits.rir)
    }

    func testEmptyFieldsAreNullNotMissing() throws {
        var training = Training()
        training.active = Session(name: "Upper", exercises: [Exercise(name: "Bench Press", sets: [TrainingSet()])], splitId: "s", startedAt: 1)
        let json = try XCTUnwrap(String(data: TrainingFile.encode(training), encoding: .utf8))
        XCTAssertTrue(json.contains("\"restUntil\":null"))
        XCTAssertTrue(json.contains("\"finishedAt\":null"))
        XCTAssertTrue(json.contains("\"kg\":null"))
        XCTAssertFalse(json.contains("\"side\""), "two-sided sets carry no side")
        XCTAssertFalse(json.contains("\"editedAt\""))
    }

    func testAnImportedWorkoutKeepsWhereItCameFrom() throws {
        let json = #"{"id":"w","name":"Push","exercises":[],"splitId":"s","startedAt":1,"finishedAt":2,"from":"Hevy"}"#
        let session = try JSONDecoder().decode(Session.self, from: Data(json.utf8))
        XCTAssertEqual(session.from, "Hevy")
        let written = try JSONSerialization.jsonObject(with: JSONEncoder().encode(session)) as! NSDictionary
        XCTAssertEqual(written, try JSONSerialization.jsonObject(with: Data(json.utf8)) as! NSDictionary)
        let own = try XCTUnwrap(String(data: JSONEncoder().encode(Session(name: "Push", exercises: [], splitId: "s", startedAt: 1)), encoding: .utf8))
        XCTAssertFalse(own.contains("\"from\""), "a workout logged here carries no from")
    }

    func testTheWebsitesNewerFieldsComeBackAsWritten() throws {
        var training = try TrainingFile.decode(fixture())
        training.sessions[0].exercises[0].was = "Bench press"
        training.settings.suggest = true
        training.settings.adapt = false
        training.settings.steps = ["bench press": 2.5]
        let json = try TrainingFile.encode(training)
        let back = try TrainingFile.decode(json)
        XCTAssertEqual(back, training)
        XCTAssertTrue(back.isValid)
        let object = try JSONSerialization.jsonObject(with: json) as! [String: Any]
        let settings = object["settings"] as! NSDictionary
        XCTAssertEqual(settings["steps"] as? NSDictionary, ["bench press": 2.5] as NSDictionary)
        XCTAssertEqual(settings["adapt"] as? Bool, false)
        let own = try XCTUnwrap(String(data: TrainingFile.encode(Training()), encoding: .utf8))
        for key in ["was", "suggest", "adapt", "steps"] { XCTAssertFalse(own.contains("\"\(key)\""), "\(key) is written only when set") }
    }

    func testOlderCopiesWithoutQuestVersionReadAsZero() throws {
        let json = #"{"version":1,"splits":[],"sessions":[],"active":null,"restUntil":null,"settings":{"unit":"kg","weeklyGoal":3,"restSeconds":90,"theme":"system"}}"#
        XCTAssertEqual(try TrainingFile.decode(Data(json.utf8)).questVersion, 0)
    }

    func testSavesAndLoadsAFile() throws {
        let file = TrainingFile(url: FileManager.default.temporaryDirectory.appendingPathComponent("\(newID()).json"))
        XCTAssertEqual(try file.load(), Training(), "no file yet is a fresh start")
        var training = Training()
        training.splits = [Split(name: "Upper")]
        try file.save(training)
        XCTAssertEqual(try file.load(), training)
        try? FileManager.default.removeItem(at: file.url)
    }

    func testWorkoutsGivenAlreadyEncodedWriteTheSameBytes() throws {
        var training = try TrainingFile.decode(fixture())
        // A name holding the key's own text must not be taken for it.
        training.splits[0].name = #""sessions":[]"#
        for sessions in [training.sessions, []] {
            training.sessions = sessions
            let spliced = try TrainingFile.encode(training, sessions: TrainingFile.encodeSessions(sessions))
            XCTAssertEqual(spliced, try TrainingFile.encode(training))
        }
    }

    func testSaverWritesTheNewestCopy() throws {
        let file = TrainingFile(url: FileManager.default.temporaryDirectory.appendingPathComponent("\(newID()).json"))
        let saver = TrainingSaver(file: file)
        var training = try TrainingFile.decode(fixture())
        for goal in 1...5 {
            training.settings.weeklyGoal = goal
            saver.save(training) { XCTFail("\($0)") }
        }
        training.sessions.removeFirst()
        saver.save(training) { XCTFail("\($0)") }
        saver.flush()
        XCTAssertEqual(try file.load(), training)
        XCTAssertEqual(try Data(contentsOf: file.url), try TrainingFile.encode(training))
        try? FileManager.default.removeItem(at: file.url)
    }

    func testIdentifiersLookLikeTheWebsites() {
        let id = newID()
        XCTAssertEqual(id, id.lowercased())
        XCTAssertEqual(id.count, 36)
    }

    func testBackupChecksMatchTheWebsites() throws {
        XCTAssertTrue(try TrainingFile.decode(fixture()).isValid, "the website's own data passes")
        var bad = try TrainingFile.decode(fixture())
        bad.settings.bodyweight = -70
        XCTAssertFalse(bad.isValid)
        bad = try TrainingFile.decode(fixture())
        bad.settings.restSeconds = 0
        XCTAssertFalse(bad.isValid)
        bad = try TrainingFile.decode(fixture())
        bad.splits.append(bad.splits[0])
        XCTAssertFalse(bad.isValid, "duplicate ids")
        bad = try TrainingFile.decode(fixture())
        bad.sessions[0].exercises[0].sets[0].kg = nil
        XCTAssertFalse(bad.isValid, "a done set without a weight")
        for steps in [["bench press": 0], ["bench press": Limits.kg + 1], ["": 2.5]] {
            bad = try TrainingFile.decode(fixture())
            bad.settings.steps = steps
            XCTAssertFalse(bad.isValid, "weight steps \(steps)")
        }
        for was in ["  ", String(repeating: "a", count: Limits.name + 1)] {
            bad = try TrainingFile.decode(fixture())
            bad.splits[0].exercises[0].was = was
            XCTAssertFalse(bad.isValid, "a split name of \(was.count) characters")
        }
    }

    func testAnUnreadableFileIsSetAsideNotDestroyed() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(newID())
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = TrainingFile(url: folder.appendingPathComponent("training.v1.json"))
        try Data("{".utf8).write(to: file.url)
        XCTAssertThrowsError(try file.load())
        try file.setAside(now: 5)
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("training.v1.unreadable-5.json")), Data("{".utf8))
        try file.save(Training())
        XCTAssertEqual(try file.load(), Training())
    }
}
