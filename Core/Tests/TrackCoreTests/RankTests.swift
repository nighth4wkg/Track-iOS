import XCTest
@testable import TrackCore

/// Muscle ranks, worked through by hand against the website's (tests/muscle-ranks.test.ts).
final class RankTests: XCTestCase {
    private func session(_ lifts: [(String, Double, Int)]) -> Session {
        var session = Session(name: "W", exercises: lifts.map { name, kg, reps in
            Exercise(name: name, sets: [TrainingSet(kg: kg, reps: reps, rir: 1, done: true)])
        }, splitId: "s", startedAt: 0)
        session.finishedAt = 1
        return session
    }

    private func rank(_ name: String, _ kg: Double, _ reps: Int, bodyweight: Double, _ muscle: Muscle, choices: [String: String] = [:]) throws -> MuscleRank {
        try XCTUnwrap([session([(name, kg, reps)])].muscleRanks(bodyweight: bodyweight, choices: choices).first { $0.muscle == muscle })
    }

    private func score(_ rank: MuscleRank) -> Double { Double(rank.rank) + rank.progress }

    func testTheGroupsMatchTheTable() {
        XCTAssertEqual(Muscle.allCases.map(\.rawValue), LiftTable.groups)
    }

    private func sideRank(_ name: String, _ kg: Double, _ reps: Int, bodyweight: Double, _ muscle: Muscle) throws -> MuscleRank {
        var one = session([(name, kg, reps)])
        one.exercises[0].sets[0].side = .left
        return try XCTUnwrap([one].muscleRanks(bodyweight: bodyweight).first { $0.muscle == muscle })
    }

    func testBenchRanksByEstimatedMaxOverBodyweight() throws {
        // 80 kg lifter: bench 1RM 100 (1.25 → Solid on 0.6/1.0/1.4/1.9), squat 100×5 ≈ 116.7 (1.46 → Solid).
        let chest = try rank("Bench Press", 100, 1, bodyweight: 80, .chest)
        XCTAssertEqual(chest.rank, 2)
        XCTAssertEqual(score(chest), 2 + (1.25 - 1) / (1.4 - 1), accuracy: 1e-9)
        XCTAssertEqual(try rank("Back squat", 100, 5, bodyweight: 80, .legs).rank, 2)
        XCTAssertEqual(chest.best?.lift, "Bench press")
        XCTAssertEqual(chest.best?.kind, .weight)
        // The cap is 8 reps: a 9th rep drops the set, the 8th still counts.
        XCTAssertNil(try rank("Bench Press", 60, 9, bodyweight: 80, .chest).best)
        XCTAssertNotNil(try rank("Bench Press", 60, 8, bodyweight: 80, .chest).best)
    }

    func testOneSideCountsMoreOnACableThanAMachineAndNeverOnAOneArmLift() throws {
        let side = LiftTable.file.sideLoad, machine = LiftTable.file.machineSideLoad
        XCTAssertEqual(score(try rank("One-Legged Leg Extension", 46, 6, bodyweight: 60, .legs)), score(try rank("Leg extension", 46 * machine, 6, bodyweight: 60, .legs)))
        XCTAssertEqual(try rank("One-Legged Leg Extension", 46, 6, bodyweight: 60, .legs).rank, 1)
        XCTAssertEqual(score(try rank("Single-arm cable curl", 20, 8, bodyweight: 60, .arms)), score(try rank("Cable curl", 20 * side, 8, bodyweight: 60, .arms)))
        XCTAssertEqual(score(try rank("Single-arm dumbbell row", 30, 8, bodyweight: 60, .back)), score(try rank("Dumbbell row", 30, 8, bodyweight: 60, .back)))
        XCTAssertEqual(try sideRank("Machine Bicep Curl", 46, 6, bodyweight: 59, .arms).rank, 3)
        XCTAssertEqual(score(try sideRank("Cable row", 30, 8, bodyweight: 60, .back)), score(try rank("Cable row", 30 * side, 8, bodyweight: 60, .back)))
        XCTAssertEqual(score(try sideRank("Dumbbell row", 30, 8, bodyweight: 60, .back)), score(try rank("Dumbbell row", 30, 8, bodyweight: 60, .back)))
    }

    func testMachinesCountAtThreeQuartersUnlessFreeWeightsAreNamed() throws {
        let at = { (name: String, muscle: Muscle) in self.score(try self.rank(name, 40, 6, bodyweight: 60, muscle)) }
        XCTAssertLessThan(try at("Cable curl", .arms), try at("Curl", .arms))
        XCTAssertEqual(try at("Dumbbell pullover", .back), try at("Pullover", .back))
        XCTAssertLessThan(try at("Machine pullover", .back), try at("Pullover", .back))
        XCTAssertEqual(try at("Hammer Strength row", .back), try at("Machine row", .back))
    }

    func testAnUnrankedMuscleAsksForALiftOrFewerReps() throws {
        XCTAssertEqual(Ranks.hint(try rank("Bench Press", 60, 5, bodyweight: 80, .arms)), "Log a curl or pushdown")
        XCTAssertEqual(Ranks.hint(try rank("Dumbbell curl", 14, 9, bodyweight: 80, .arms)), "Log 8 reps or fewer")
        XCTAssertEqual(Ranks.hint(try rank("Pull-up", 0, 13, bodyweight: 80, .back)), "Log 12 reps or fewer")
        XCTAssertNil(Ranks.hint(try rank("Dumbbell curl", 14, 8, bodyweight: 80, .arms)))
        XCTAssertEqual(try rank("Pull-up", 0, 10, bodyweight: 80, .back).rank, 2)
        XCTAssertNotNil(try rank("Weighted pull-up", 20, 12, bodyweight: 80, .back).best)
    }

    func testTheBarsScaleWithBodyweight() throws {
        XCTAssertEqual(Ranks.barScale(80), 1)
        XCTAssertEqual(Ranks.barScale(59), 1.1067, accuracy: 0.001)
        XCTAssertEqual(Ranks.barScale(100), 0.9284, accuracy: 0.001)
        XCTAssertEqual(Ranks.barScale(20), Ranks.barScale(50))
        XCTAssertEqual(Ranks.barScale(400), Ranks.barScale(120))
        for (name, muscle) in [("Bench Press", Muscle.chest), ("Back squat", .legs), ("Machine Bicep Curl", .arms)] {
            let at80 = score(try rank(name, 80, 1, bodyweight: 80, muscle))
            XCTAssertEqual(score(try rank(name, 59 * Ranks.barScale(59), 1, bodyweight: 59, muscle)), at80, accuracy: 1e-9, name)
            XCTAssertEqual(score(try rank(name, 100 * Ranks.barScale(100), 1, bodyweight: 100, muscle)), at80, accuracy: 1e-9, name)
        }
    }

    func testCoreCardioAndHighRepSetsDontRank() {
        let ranks = [session([("Plank", 20, 1), ("Treadmill", 5, 1), ("Bench Press", 60, 15)])].muscleRanks(bodyweight: 80)
        XCTAssertTrue(ranks.allSatisfy { $0.rank == 0 && $0.best == nil })
    }

    func testPairsCountBothDumbbellsAndTwoHandedImplementsShareASide() throws {
        // Incline press, 30 kg dumbbells: 2 × 30 × 1.3 = 78 kg on the barbell standard.
        XCTAssertEqual(score(try rank("Incline dumbbell press", 30, 1, bodyweight: 80, .chest)), score(try rank("Incline bench press", 78, 1, bodyweight: 80, .chest)), accuracy: 1e-9)
        XCTAssertEqual(score(try rank("Rope hammer curl", 30, 8, bodyweight: 80, .arms)), score(try rank("Cable curl", 30, 8, bodyweight: 80, .arms)))
        XCTAssertEqual(score(try rank("Kettlebell deadlift", 40, 1, bodyweight: 80, .back)), score(try rank("Deadlift", 40, 1, bodyweight: 80, .back)))
    }

    func testBodyweightLiftsCountTheBodyPlusAddedOrMinusAssistance() throws {
        // Pull-up: 80 × (1 + 8/30) = 101.3, 1.27 × bodyweight → Novice (Solid is 1.33: 10 reps).
        let plain = try rank("Pull-up", 0, 8, bodyweight: 80, .back)
        XCTAssertEqual(plain.name, "Novice")
        XCTAssertEqual(plain.best?.kind, .added)
        let helped = try rank("Assisted pull-up machine", 20, 8, bodyweight: 80, .back)
        XCTAssertEqual(helped.best?.kind, .assisted)
        XCTAssertLessThan(score(helped), score(plain))
        let lessHelp = try XCTUnwrap(helped.next?.kg)
        XCTAssertLessThan(lessHelp, 20)
        XCTAssertEqual(try rank("Assisted pull-up machine", lessHelp, 8, bodyweight: 80, .back).rank, helped.rank + 1)
        XCTAssertEqual(try rank("Pull-up", try XCTUnwrap(plain.next?.kg), 8, bodyweight: 80, .back).rank, plain.rank + 1)
        XCTAssertNil(try rank("Assisted dip", 90, 5, bodyweight: 80, .chest).best)
    }

    func testTheNextTargetReachesTheNextRank() throws {
        for (name, muscle) in [("Bench Press", Muscle.chest), ("Machine shoulder press", .shoulders), ("One-Legged Leg Extension", .legs),
                               ("Dumbbell row", .back), ("Incline dumbbell press", .chest), ("Dips", .chest), ("Power clean", .back)] {
            let now = try rank(name, 10, 8, bodyweight: 75, muscle)
            let next = try XCTUnwrap(now.next, name)
            XCTAssertEqual(try rank(name, next.kg, next.reps, bodyweight: 75, muscle).rank, now.rank + 1, name)
        }
    }

    func testFullBodyBarbellLiftsCountTowardEachGroupTheyTrain() throws {
        // 80 kg lifter: power clean 80 (1.0× bodyweight, Solid on 0.6/0.98/1.43/1.88), snatch 60 (0.75×, Novice on 0.48/0.78/1.14/1.5).
        let ranked = { (name: String, kg: Double) in [self.session([(name, kg, 1)])].muscleRanks(bodyweight: 80).filter { $0.best != nil } }
        XCTAssertEqual(ranked("Power clean", 80).map { "\($0.muscle) \($0.rank)" }, ["\(Muscle.back) 2", "\(Muscle.legs) 2"])
        XCTAssertEqual(ranked("Snatch", 60).map { "\($0.muscle) \($0.rank)" }, ["\(Muscle.back) 1", "\(Muscle.shoulders) 1", "\(Muscle.legs) 1"])
        // Each group keeps its own best: a bigger squat takes Legs, the clean still holds Back.
        let both = [session([("Power clean", 80, 1), ("Back squat", 160, 1)])].muscleRanks(bodyweight: 80)
        XCTAssertEqual(both.first { $0.muscle == .legs }?.best?.lift, "Squat")
        XCTAssertEqual(both.first { $0.muscle == .back }?.best?.lift, "Clean")
        for name in ["Kettlebell clean", "Dumbbell snatch", "Kettlebell swing", "Clean pull"] {
            XCTAssertTrue([session([(name, 40, 5)])].muscleRanks(bodyweight: 80).allSatisfy { $0.best == nil }, name)
        }
    }

    func testMovingANameToAGroupRanksItThereOrStopsItCounting() throws {
        XCTAssertNil(try rank("Pec smasher", 100, 1, bodyweight: 80, .chest).best)
        let chosen = try rank("Pec smasher", 100, 1, bodyweight: 80, .chest, choices: [LiftTable.nameKey("Pec smasher"): "Chest"])
        XCTAssertEqual(chosen.rank, 2)
        XCTAssertEqual(chosen.best?.lift, "Bench press")
        XCTAssertNil(try rank("Bench press", 100, 1, bodyweight: 80, .chest, choices: [LiftTable.nameKey("Bench press"): "none"]).best)
        // A known lift keeps its own standard where it's moved, and leaves the group it counted for.
        let moved = [LiftTable.nameKey("Back squat"): "Back"]
        XCTAssertEqual(try rank("Back squat", 100, 5, bodyweight: 80, .back, choices: moved).best?.lift, "Squat")
        XCTAssertNil(try rank("Back squat", 100, 5, bodyweight: 80, .legs, choices: moved).best)
        XCTAssertEqual(score(try rank("Back squat", 100, 5, bodyweight: 80, .back, choices: moved)),
                       score(try rank("Back squat", 100, 5, bodyweight: 80, .legs)))
    }

    func testEachLoggedNameOnceWithWhereItCountsNowAndOnItsOwn() {
        let sessions = [session([("Bench Press", 60, 5), ("bench press", 70, 5), ("Pec smasher", 50, 5), ("Power clean", 60, 3)])]
        let rows = sessions.countedNames(choices: [LiftTable.nameKey("Power clean"): "Legs"])
        XCTAssertEqual(rows.map { "\($0.name)|\($0.groups.joined(separator: ","))|\($0.auto.joined(separator: ","))|\($0.chosen)|\($0.known)" }, [
            "bench press|Chest|Chest|false|true",
            "Pec smasher|||false|false",
            "Power clean|Legs|Back,Legs|true|true",
        ])
    }

    func testEliteIsTheTop() throws {
        let chest = try rank("Bench Press", 140, 3, bodyweight: 80, .chest)
        XCTAssertEqual(chest.name, "Elite")
        XCTAssertEqual(chest.progress, 1)
        XCTAssertNil(chest.next)
    }

    func testABadBodyweightDoesNotCrash() {
        XCTAssertTrue([session([("Bench Press", 80, 5), ("Pull-up", 0, 5)])].muscleRanks(bodyweight: -70).allSatisfy { $0.rank >= 0 })
    }
}
