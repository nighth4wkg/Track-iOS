import Foundation
import TrackCore

/// For the UI tests (UITests/, .github/workflows/uitests.yml): TRACK_SEED hands over the training each test starts
/// from. Only with -dryRun too, so the seed is never saved over a real training. The motion test's launch starts on
/// `workouts` made-up ones instead.
enum TestSeed {
    static func apply(_ model: AppModel) {
        if AppModel.testLaunch {
            model.restore(made())
        } else if AppModel.dryRun, let json = ProcessInfo.processInfo.environment["TRACK_SEED"], let seed = try? TrainingFile.decode(Data(json.utf8)) {
            model.restore(seed)
        }
    }

    private static let workouts = 600

    /// The starter splits (5 exercises of 3 sets) and a workout of each in turn, every day and a half back from now.
    private static func made() -> Training {
        var training = Training()
        training.splits = SplitTemplate.all.map { $0.makeSplit() }
        let now = nowMillis(), day = 86_400_000
        training.sessions = (0..<workouts).map { index in
            let split = training.splits[index % training.splits.count], started = now - (index + 1) * day * 3 / 2
            let exercises = split.exercises.map { exercise in
                Exercise(id: exercise.id, name: exercise.name, sets: exercise.sets.map { _ in TrainingSet(kg: Double(40 + index % 20), reps: 8, done: true) })
            }
            return Session(name: split.name, exercises: exercises, splitId: split.id, startedAt: started, finishedAt: started + day / 24)
        }
        return training
    }
}
