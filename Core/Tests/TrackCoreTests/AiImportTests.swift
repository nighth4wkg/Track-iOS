import XCTest
@testable import TrackCore

// The PWA's ai-workout tests, in short.
final class AiImportTests: XCTestCase {
    private func reply(_ inner: String, stop: String = "STOP") -> Data {
        let quoted = String(data: try! JSONEncoder().encode(inner), encoding: .utf8)!
        return Data("{\"candidates\":[{\"finishReason\":\"\(stop)\",\"content\":{\"parts\":[{\"text\":\(quoted)}]}}]}".utf8)
    }

    func testAnswerIsRepairedThenChecked() throws {
        let inner = """
        {"name":null,"exercises":[{"name":" Bench press ","sets":[{"weight":"62.5","unit":"kgs","reps":8,"rir":1.5},{"weight":-5,"unit":"stone","reps":8.5,"rir":true}]},
        {"name":"Curl","sets":[]},{"name":"Row","sets":"x"},"junk"]}
        """
        var workout = try AiWorkout.answer(reply(inner), unit: .lb)
        XCTAssertEqual(workout.name, "Imported workout")
        XCTAssertEqual(workout.exercises.map(\.name), ["Bench press"], "no sets: dropped")
        let sets = workout.exercises[0].sets
        XCTAssertEqual(sets.map { "\($0.weight.map { "\($0)" } ?? "-") \($0.unit) \($0.reps.map { "\($0)" } ?? "-") \($0.rir.map { "\($0)" } ?? "-")" },
                       ["62.5 kg 8.0 2.0", "- lb - -"])
        XCTAssertEqual(try workout.split().exercises[0].sets.map(\.kg), [62.5, nil])
        workout.exercises[0].sets[1].reps = 8.5
        XCTAssertThrowsError(try workout.split()) { XCTAssertEqual($0 as? TrainingError, .problem("Exercise 1, set 2: Check the names and numbers.")) }
        workout.name = " "
        XCTAssertThrowsError(try workout.split()) { XCTAssertEqual($0 as? TrainingError, .problem("Enter a split name up to 100 characters.")) }
        XCTAssertThrowsError(try AiWorkout.answer(reply("{}", stop: "MAX_TOKENS"), unit: .kg))
        XCTAssertThrowsError(try AiWorkout.answer(reply("{\"exercises\":[]}"), unit: .kg)) {
            XCTAssertEqual($0 as? TrainingError, .problem("No exercises found. Try a clearer workout picture."))
        }
    }
}
