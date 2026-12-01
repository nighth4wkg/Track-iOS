import XCTest
@testable import TrackCore

// The PWA's tests/suggested-sets.test.ts.
final class SuggestedSetsTests: XCTestCase {
    private func set(_ kg: Double, _ reps: Int, _ rir: Int, done: Bool = true, side: Side? = nil) -> TrainingSet {
        TrainingSet(kg: kg, reps: reps, rir: rir, done: done, side: side)
    }
    private func numbers(_ set: TrainingSet?) -> [Double]? { set.map { [$0.kg!, Double($0.reps!), Double($0.rir!)] } }
    private func session(_ at: Int, _ exercises: [(String, [TrainingSet])]) -> Session {
        Session(name: "Workout", exercises: exercises.map { Exercise(name: $0.0, sets: $0.1) }, splitId: "split", startedAt: at - 1, finishedAt: at)
    }

    func testRepsFirstThenWeight() {
        XCTAssertEqual(numbers(Suggest.set(after: set(100, 10, 2), step: 2.5)), [100, 11, 2])
        XCTAssertEqual(numbers(Suggest.set(after: set(100, 12, 3), step: 2.5)), [102.5, 8, 2])
        XCTAssertEqual(numbers(Suggest.set(after: set(70, 12, 2), step: 5)), [75, 8, 2])
        XCTAssertEqual(numbers(Suggest.set(after: set(100, 10, 1), step: 2.5)), [100, 10, 2])
        XCTAssertNil(Suggest.set(after: nil, step: 2.5))
        XCTAssertNil(Suggest.set(after: set(100, 10, 2, done: false), step: 2.5))
        XCTAssertEqual(Suggest.set(after: set(5, 10, 1), step: 10, shift: -1)?.kg, 0, "never below zero")
    }

    func testBodyOnlyGoesOnByReps() {
        XCTAssertEqual(numbers(Suggest.set(after: set(0, 12, 3), step: 2.5, bodyOnly: true)), [0, 13, 2])
        XCTAssertEqual(numbers(Suggest.set(after: set(0, 40, 2), step: 2.5, bodyOnly: true)), [0, 41, 2])
        XCTAssertEqual(numbers(Suggest.set(after: set(0, Limits.reps, 3), step: 2.5, bodyOnly: true)), [0, Double(Limits.reps), 2])
        XCTAssertEqual(numbers(Suggest.set(after: set(0, 12, 3), step: 2.5)), [2.5, 8, 2])
        XCTAssertEqual(numbers(Suggest.set(after: set(10, 12, 3), step: 2.5, bodyOnly: true)), [12.5, 8, 2])
        XCTAssertEqual(Suggest.set(after: set(0, 10, 4), step: 2.5, shift: 2, bodyOnly: true)?.kg, 0)
        XCTAssertEqual(Suggest.set(after: set(10, 10, 4), step: 2.5, shift: 2, bodyOnly: true)?.kg, 15)
        XCTAssertEqual([Suggest.nextRule(set(0, 12, 3), held: true), Suggest.nextRule(set(0, 12, 3), held: false), Suggest.nextRule(set(0, 12, 1), held: true)], [.rep, .weight, .same])
        XCTAssertEqual(["Sit-up", "Plank", "Lunge", "Pull-up", "Dip", "Push-up"].map(LiftTable.isBodyOnly), [true, true, true, false, false, false])
        XCTAssertEqual(["Pull-up", "Dip", "Push-up"].map(LiftTable.isBodyweight), [true, true, true])
    }

    func testWeightStepIsTheSmallestGap() {
        XCTAssertEqual(Suggest.weightStep([], "Bench press"), Suggest.step)
        XCTAssertEqual(Suggest.weightStep([session(1, [("Bench press", [set(100, 8, 2)])])], "Bench press"), Suggest.step)
        XCTAssertEqual(Suggest.weightStep([session(1, [("Chest press", [set(70, 8, 2), set(80, 8, 2)])]), session(2, [("Chest press", [set(75, 8, 2)])])], "Chest press"), 5)
        XCTAssertEqual(Suggest.weightStep([session(1, [("Chest press", [set(70, 8, 2), set(75, 8, 2)])])], "Bench press"), Suggest.step)
    }

    func testTodayShift() {
        let sets = [set(100, 8, 0), set(100, 8, 2), set(100, 8, 4), set(100, 8, 2, done: false)]
        XCTAssertEqual((0...3).map { Suggest.todayShift(sets, $0) }, [0, -1, -1, 0])
        let pair = [set(20, 8, 0, side: .left), set(20, 8, 1, side: .right), set(20, 8, 2, done: false, side: .left), set(20, 8, 2, done: false, side: .right)]
        XCTAssertEqual([2, 3].map { Suggest.todayShift(pair, $0) }, [-1, -1])
        XCTAssertEqual(Suggest.todayShift(pair, 1), 0)
    }

    func testWhyAndTargets() {
        let last = Exercise(name: "Bench press", sets: [set(100, 12, 3), set(100, 10, 1)])
        var today = Exercise(name: "Bench press", sets: [set(102.5, 8, 0), TrainingSet(), TrainingSet()])
        today.sets[0].done = true
        let targets = Suggest.targets(today, last: last, step: 2.5, adapt: true, repsOnly: false)
        XCTAssertNil(targets[0], "done: no grey target")
        XCTAssertEqual(numbers(targets[1]), [97.5, 10, 2], "a hard set before: one step lighter")
        XCTAssertEqual(numbers(targets[2]), [97.5, 10, 2], "past last time's count: its final set")
        let rows = Suggest.why(last: last.sets[1], target: targets[1]!, step: 2.5, repsOnly: false, unit: .kg)
        XCTAssertEqual(rows.map(\.value), ["100 kg × 10 · RIR 1", "RIR 1: same again", "Earlier sets: −2.5 kg", "97.5 kg × 10"])
        XCTAssertEqual(Suggest.why(last: last.sets[0], target: Suggest.set(after: last.sets[0], step: 2.5)!, step: 2.5, repsOnly: false, unit: .kg)[1].value,
                       "12 reps: +2.5 kg, 8 reps")
    }

    func testCycleStep() {
        var training = Training()
        let steps = (0...5).map { _ -> Double? in training.cycleStep("Bench press"); return training.settings.steps?["bench press"] }
        XCTAssertEqual(steps, [1, 2, 2.5, 5, 10, nil])
        training.settings.unit = .lb
        training.cycleStep("Bench press")
        XCTAssertEqual(training.settings.steps!["bench press"]!, 2.5 / Limits.poundsPerKilogram, accuracy: 0.001)
    }

    func testLoggedBodyOnly() {
        let sessions = [
            session(300, [("Dead hang", [set(0, 30, 2), set(0, 25, 1)])]),
            session(400, [("Sissy squat", [set(10, 8, 2)])]), session(200, [("Sissy squat", [set(0, 12, 2)])]),
            session(250, [("Hip airplane", [set(0, 8, 2), set(5, 8, 2)])]),
            session(260, [("Copenhagen plank", [set(0, 20, 2)]), ("Copenhagen plank", [set(4, 20, 2)])]),
            session(100, [("Dead hang", [set(20, 10, 2)])]),
            session(500, [("Wall walk", [set(7, 5, 2, done: false), set(0, 5, 2)])]),
        ]
        let body = Suggest.loggedBodyOnly(sessions)
        XCTAssertEqual(body.sorted(), ["dead hang", "wall walk"])
        XCTAssertTrue(body.contains(LiftTable.nameKey("Dead-Hang")))
        XCTAssertTrue(Suggest.loggedBodyOnly([]).isEmpty)
        let typed = TrainingSet().edited(weight: "", reps: "30", rir: "2", unit: .kg, autoLog: true, bodyweight: body.contains("dead hang"))
        let ticked = try? TrainingSet().edited(weight: "", reps: "30", rir: "2", unit: .kg).toggledDone(bodyweight: body.contains("dead hang"))
        XCTAssertEqual([typed.kg, ticked?.kg], [0, 0])
        XCTAssertEqual([typed.done, ticked?.done], [true, true])
    }
}
