import XCTest
@testable import TrackCore

// The PWA's tests/search-and-flow.test.ts, on the app's catalog.
final class ExerciseSearchTests: XCTestCase {
    private let catalog: [String] = {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../App/Resources/exercises.json")
        return (try? JSONDecoder().decode([String].self, from: Data(contentsOf: url))) ?? []
    }()

    func testPopularFirstThenYourOwn() {
        XCTAssertEqual(Array(ExerciseSearch.ranked(catalog, "", usage: [:]).prefix(12)), ExerciseSearch.popular)
        let usage = ExerciseSearch.usage(splits: [Split(name: "A", exercises: [Exercise.new(named: "Cable lat prayer")])], sessions: [])
        XCTAssertEqual(ExerciseSearch.ranked(catalog + ["Cable lat prayer"], "", usage: usage).first, "Cable lat prayer")
    }

    func testAliasesOrderOmissionsAndTypos() {
        for (query, expected) in [("db bench", "Dumbbell bench press"), ("ohp", "Overhead press"), ("rdl", "Romanian deadlift"),
                                  ("benhc pres", "Bench press"), ("bench dumbell", "Dumbbell bench press"), ("lat pulldwn", "Lat pulldown")] {
            XCTAssertTrue(ExerciseSearch.ranked(catalog, query, usage: [:]).prefix(6).contains(expected), "\(query) should find \(expected)")
        }
        XCTAssertTrue(ExerciseSearch.ranked(catalog, "zzqzxxqq", usage: [:]).isEmpty)
    }

    func testExactAndUsedFirst() {
        let names = catalog + ["สควอท"]
        let usage = ExerciseSearch.usage(splits: [Split(name: "A", exercises: ["Back squat", "Barbell row", "สควอท"].map(Exercise.new(named:)))], sessions: [])
        XCTAssertEqual(ExerciseSearch.ranked(names, "squat", usage: usage).first, "Back squat")
        XCTAssertEqual(ExerciseSearch.ranked(names, "row", usage: usage).first, "Barbell row")
        XCTAssertLessThan(ExerciseSearch.ranked(names, "chin", usage: usage).count, 30)
        XCTAssertFalse(ExerciseSearch.ranked(names, "pullup", usage: usage).prefix(5).contains("Face pull"))
        for query in ["สควอท", "สคว", "sentadilla"] { XCTAssertTrue(ExerciseSearch.ranked(names, query, usage: usage).contains("สควอท"), query) }
    }
}
