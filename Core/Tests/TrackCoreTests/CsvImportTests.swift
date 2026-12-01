import XCTest
@testable import TrackCore

// The PWA's csv-import and csv-time tests, in short.
final class CsvImportTests: XCTestCase {
    func testStrongFile() throws {
        let text = "\u{FEFF}\"Workout #\";\"Date\";\"Workout Name\";\"Duration (sec)\";\"Exercise Name\";\"Set Order\";\"Weight (kg)\";\"Reps\";\"RPE\"\n"
            + "\"1\";\"2024-03-01 18:30:00\";\"Push\";\"3600\";\"Bench Press (Barbell)\";\"W\";\"40\";\"10\";\"\"\n"
            + "\"1\";\"2024-03-01 18:30:00\";\"Push\";\"3600\";\"Bench Press (Barbell)\";\"1\";\"80,5\";\"8\";\"8.5\"\n"
            + "\"1\";\"2024-03-01 18:30:00\";\"Push\";\"3600\";\"Squat (Barbell)\";\"1\";\"100\";\"5\";\"\"\n"
            + "\"2\";\"2024-03-03 18:30:00\";\"Push\";\"60\";\"Plank\";\"1\";\"\";\"\";\"\"\n"
        var here = Training()
        here.splits = [Split(id: "p", name: "push")]
        let found = try CsvImport(text, existing: here, unit: .kg, library: ["Barbell bench press", "Back squat", "Front squat"])
        XCTAssertEqual(found.app, "Strong")
        XCTAssertEqual(found.sessions.count, 1, "a workout of only timed rows is left out")
        let session = found.sessions[0]
        XCTAssertEqual(session.splitId, "p")
        XCTAssertEqual(session.finishedAt! - session.startedAt, 3_600_000)
        XCTAssertEqual(session.exercises.map { "\($0.name) \($0.sets.map { "\($0.kg!)x\($0.reps!)@\($0.rir!)" })" },
                       ["Bench Press (Barbell) [\"80.5x8@2\"]", "Squat (Barbell) [\"100.0x5@0\"]"], "warm-up left out, no RPE is RIR 0")
        XCTAssertEqual(found.names.map { "\($0.name)>\($0.to ?? "own")" }, ["Bench Press (Barbell)>Barbell bench press", "Squat (Barbell)>Back squat"])
        let named = CsvImport.named(found.sessions, ["Bench Press (Barbell)": "Barbell bench press"])
        XCTAssertEqual(named[0].exercises.map(\.name), ["Barbell bench press", "Squat (Barbell)"])
        var again = here
        again.sessions = found.sessions
        XCTAssertThrowsError(try CsvImport("Date,Name\n", existing: again, unit: .kg))
        XCTAssertEqual(try CsvImport(text, existing: again, unit: .kg).skipped, 1)
    }

    func testHevyFileAndTimes() throws {
        let text = "\"title\",\"start_time\",\"end_time\",\"exercise_title\",\"set_type\",\"weight_lbs\",\"reps\",\"rpe\"\n"
            + "\"\",\"5 Dec 2025, 11:37\",\"5 Dec 2025, 12:37\",\"Pull Up\",\"normal\",\"\",\"10\",\"9\"\n"
        let found = try CsvImport(text, existing: Training(), unit: .kg)
        XCTAssertEqual(found.app, "Hevy")
        XCTAssertEqual(found.sessions.first?.name, "Workout")
        XCTAssertEqual(found.sessions.first?.exercises.first?.sets.first?.kg, 0)
        let day = { (text: String) in CsvImport.time(text).map { Calendars.local.dateComponents([.year, .month, .day, .hour, .minute], from: Date(timeIntervalSince1970: Double($0) / 1000)) } }
        for text in ["2025-01-20 12:00", "Jan 20, 2025, 12:00 PM", "20.01.2025, 12:00", "20 janv. 2025, 12:00", "2025/01/20 12:00"] {
            XCTAssertEqual(day(text)?.day, 20, text)
            XCTAssertEqual(day(text)?.hour, 12, text)
        }
        XCTAssertNil(CsvImport.time("2025-02-30 12:00"))
        XCTAssertEqual(CsvImport.duration("1h 5m"), 3900)
        XCTAssertEqual(CsvImport.number("1,234.5", thousands: true), 1234.5)
    }
}
