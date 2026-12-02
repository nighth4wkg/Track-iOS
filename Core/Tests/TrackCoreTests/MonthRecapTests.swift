import XCTest
@testable import TrackCore

/// The month recap, with the website's own cases (tests/month-recap.test.ts).
final class MonthRecapTests: XCTestCase {
    private let calendar = Calendars.local
    private func at(_ month: Int, _ day: Int) -> Int { millis(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 18))!) }
    private var later: Int { millis(calendar.date(from: DateComponents(year: 2027, month: 1, day: 1))!) }
    private func set(_ kg: Double, _ reps: Int, _ side: Side? = nil) -> TrainingSet { TrainingSet(kg: kg, reps: reps, rir: 2, done: true, side: side) }
    private func workout(_ id: String, _ time: Int, _ exercises: [Exercise]) -> Session {
        Session(id: id, name: "Push", exercises: exercises, splitId: "split", startedAt: time - 3_600_000, finishedAt: time)
    }
    private var sessions: [Session] {
        [workout("c", at(11, 9), [Exercise(name: "Bench Press", sets: [set(100, 9), set(100, 8)])]),
         workout("b", at(11, 2), [Exercise(name: "Bench Press", sets: [set(100, 8)]),
                                  Exercise(name: "One arm dumbbell row", sets: [set(30, 10, .left), set(30, 10, .right)])]),
         workout("a", at(10, 30), [Exercise(name: "bench press", sets: [set(100, 7)])])]
    }

    func testCountsOnlyThatMonthAndAPairAsOneSet() throws {
        let recap = try XCTUnwrap(sessions.monthRecap(year: 2026, month: 11, now: later))
        XCTAssertEqual(recap.workouts, 2)
        XCTAssertEqual(recap.days.count, 2)
        XCTAssertEqual(recap.sets, 4)
        XCTAssertEqual(recap.volume, 3_100)
        XCTAssertEqual(recap.before, 700)
        XCTAssertEqual(recap.streak, 0)
        let week = try XCTUnwrap((sessions + [workout("d", at(11, 28), [Exercise(name: "Bench Press", sets: [set(90, 8)])])]).monthRecap(year: 2026, month: 11, now: later))
        XCTAssertEqual(week.streak, 1)
    }

    func testNewestBestPerExerciseAndEmptyMonths() throws {
        let recap = try XCTUnwrap(sessions.monthRecap(year: 2026, month: 11, now: later))
        XCTAssertEqual(recap.bests.map { [$0.now.exercise, "\($0.now.reps)", "\($0.was.reps)"] }, [["Bench Press", "9", "8"]])
        let day = try XCTUnwrap([workout("n", at(11, 7), [Exercise(name: "Leg Press", sets: [set(182.5, 8), set(182.5, 7), set(182.5, 6)])]),
                                 workout("o", at(11, 3), [Exercise(name: "Leg Press", sets: [set(180, 8), set(180, 7), set(180, 6)])])]
            .monthRecap(year: 2026, month: 11, now: later))
        XCTAssertEqual(day.bests.map { [$0.now.kg, Double($0.now.reps), $0.was.kg] }, [[182.5, 8, 180]])
        XCTAssertEqual(day.lift?.fresh, true)
        XCTAssertNil(sessions.monthRecap(year: 2026, month: 9, now: later))
        XCTAssertNil(sessions.monthRecap(year: 2026, month: 1, now: later))
    }

    func testBestLiftIsTheHeaviestSet() throws {
        let lift = try XCTUnwrap(sessions.monthRecap(year: 2026, month: 11, now: later)?.lift)
        XCTAssertEqual([lift.exercise, "\(lift.kg)", "\(lift.reps)", "\(lift.time)", "\(lift.fresh)"], ["Bench Press", "100.0", "9", "\(at(11, 9))", "true"])
        XCTAssertEqual(sessions.monthRecap(year: 2026, month: 10, now: later)?.lift?.fresh, false)
    }

    func testGoalAndUnfinishedMonth() {
        XCTAssertEqual(MonthRecap.goal(3, year: 2026, month: 10), 13)
        XCTAssertEqual(MonthRecap.goal(3, year: 2026, month: 2), 12)
        let december = millis(calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))!)
        XCTAssertNil(sessions.monthRecap(year: 2026, month: 11, now: at(11, 30)))
        XCTAssertNil(sessions.monthRecap(year: 2026, month: 11, now: december - 1))
        XCTAssertEqual(sessions.monthRecap(year: 2026, month: 11, now: december)?.workouts, 2)
    }
}
