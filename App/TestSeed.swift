import Foundation
import TrackCore

/// For the UI tests (UITests/, .github/workflows/uitests.yml): TRACK_SEED hands over the training each test starts
/// from. Only with -dryRun too, so the seed is never saved over a real training.
enum TestSeed {
    static func apply(_ model: AppModel) {
        if AppModel.dryRun, let json = ProcessInfo.processInfo.environment["TRACK_SEED"], let seed = try? TrainingFile.decode(Data(json.utf8)) {
            model.restore(seed)
        }
    }
}
