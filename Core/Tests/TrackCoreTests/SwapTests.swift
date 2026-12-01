import XCTest
@testable import TrackCore

// The PWA's tests/swap-today.test.ts.
final class SwapTests: XCTestCase {
    private func set(_ id: String, _ done: Bool, _ side: Side? = nil) -> TrainingSet {
        TrainingSet(id: id, kg: done ? 60 : nil, reps: done ? 8 : nil, rir: done ? 2 : nil, done: done, side: side)
    }
    private func workout(_ sets: [TrainingSet]) -> Training {
        var training = Training()
        training.splits = [Split(id: "split", name: "Push A", exercises: [
            Exercise(id: "e0", name: "Dip", sets: [set("z", false)]),
            Exercise(id: "e1", name: "Bench Press", sets: sets.map { TrainingSet(id: $0.id, side: $0.side) }),
        ])]
        training.active = Session(id: "a", name: "Push A", exercises: [Exercise(id: "e0", name: "Dip", sets: [set("y", true)]),
                                                                    Exercise(id: "e1", name: "Bench Press", sets: sets)], splitId: "split", startedAt: 1000)
        return training
    }
    private func ids(_ training: Training) -> [[String]] {
        training.active!.exercises.map { [$0.name, $0.sets.map(\.id).joined(), $0.was ?? "", $0.keptFrom ?? ""] }
    }
    private var four: [TrainingSet] { [set("a", true), set("b", true), set("c", false), set("d", false)] }

    func testSwapKeepsDoneSetsOnTheOldCard() throws {
        var swapped = workout(four)
        swapped.swapActive("e1", for: "Chest press machine", was: "Bench Press")
        XCTAssertEqual(ids(swapped), [["Dip", "y", "", ""], ["Bench Press", "ab", "", "e1"], ["Chest press machine", "cd", "Bench Press", ""]])
        var synced = swapped
        synced.syncRoutine()
        XCTAssertEqual(synced.splits[0].exercises.map { "\($0.id) \($0.name) \($0.sets.count)" }, ["e0 Dip 1", "e1 Bench Press 4"], "today only")
        for index in swapped.active!.exercises.indices {
            swapped.active!.exercises[index].sets = swapped.active!.exercises[index].sets.map { TrainingSet(id: $0.id, kg: 50, reps: 8, rir: 2, done: true) }
        }
        try swapped.finish(now: 2000)
        XCTAssertEqual(swapped.sessions[0].exercises.map { "\($0.name) \($0.sets.count) \($0.was == nil && $0.keptFrom == nil)" },
                       ["Dip 1 true", "Bench Press 2 true", "Chest press machine 2 true"])
    }

    func testSwapForGoodKeepsTheSlotsSetCount() {
        var training = workout(four)
        training.swapActive("e1", for: "Chest press machine")
        training.edit("split") { $0.exercises[1].name = "Chest press machine" }
        training.active!.exercises[2].sets.append(set("x", false))
        training.syncRoutine()
        XCTAssertEqual(training.splits[0].exercises.map { "\($0.name) \($0.sets.count)" }, ["Dip 1", "Chest press machine 4"])
    }

    func testRenameFreshSetAndPairs() {
        var plain = workout([set("c", false), set("d", false)])
        plain.swapActive("e1", for: "Pec deck", was: "Bench Press")
        XCTAssertEqual(Array(ids(plain).dropFirst()), [["Pec deck", "cd", "Bench Press", ""]])
        var all = workout([set("a", true), set("b", true)])
        all.swapActive("e1", for: "Pec deck")
        XCTAssertEqual(all.active!.exercises.dropFirst().map { "\($0.name) \($0.sets.count) \($0.sets.contains(where: \.done))" }, ["Bench Press 2 true", "Pec deck 1 false"])
        var sides = workout([set("a", true, .left), set("b", false, .right), set("c", false, .left), set("d", false, .right)])
        sides.swapActive("e1", for: "Single-arm row")
        XCTAssertEqual(ids(sides).dropFirst().map { Array($0.prefix(2)) }, [["Bench Press", "ab"], ["Single-arm row", "cd"]])
    }

    func testUndoPutsTheSwapBack() {
        let start = workout(four), before = start.active!.exercises[1]
        var swapped = start
        swapped.swapActive("e1", for: "Pec deck", was: "Bench Press", keptId: "k")
        var back = swapped
        XCTAssertTrue(back.unswapActive(session: "a", before: before, keptId: "k"))
        XCTAssertEqual(back.active, start.active)
        var renamed = swapped
        renamed.edit("split") { $0.exercises[1].name = "Pec deck" }
        XCTAssertTrue(renamed.unswapActive(session: "a", before: before, keptId: "k", splitName: "Bench Press"))
        XCTAssertEqual(renamed.splits[0].exercises[1].name, "Bench Press")
        var done = workout([set("a", true)])
        let one = done.active!.exercises[1]
        done.swapActive("e1", for: "Pec deck", keptId: "k")
        XCTAssertTrue(done.unswapActive(session: "a", before: one, keptId: "k"))
        XCTAssertEqual(done.active, workout([set("a", true)]).active, "the fresh set goes")
        var other = swapped
        other.active!.id = "other"
        XCTAssertFalse(other.unswapActive(session: "a", before: before, keptId: "k"))
    }
}
