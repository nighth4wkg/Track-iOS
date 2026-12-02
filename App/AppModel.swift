import Foundation
import SwiftUI
import Observation
import TrackCore

enum AppTab: Hashable, CaseIterable { case home, history, progress, rank }

/// A page opened over a tab, as the PWA's deeper routes: back returns to what was under it.
enum Route: Hashable {
    case split(String), lift(String), session(String), settings, recap(year: Int, month: Int)
}


/// Something shown in a sheet over the screen (UI/Overlays.swift draws them, newest on top).
struct Presented: Identifiable {
    let id = UUID()
    let view: AnyView
    /// As tall as the screen whatever it holds (the picker, whose list grows and shrinks as you search).
    let tall: Bool
    /// Its view's type: a sheet built as its button was held is used only by a present of the same kind.
    var kind: ObjectIdentifier
}

/// A question before something that can't be taken back, shown in Track's own dialog (as the website's).
struct Confirm: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    let label: String
    var destructive = false
    let action: () -> Void
}

/// What the motion check does on the workout screen, whose state is its own.
enum BenchMove: Equatable {
    case card(String), focus(String?), arrange(Bool)
    /// The workout's page: scrolled down (or back to its top) as a finger would, the jump key tapped.
    case scroll(down: Bool), jump
}

/// A short note at the bottom ("Set removed"), with Undo when there's something to bring back.
struct Toast: Identifiable, Equatable {
    let id = UUID()
    let text: String
    /// Puts back what was removed; false when it can't (the PWA's restore).
    var undo: (() -> Bool)?
    /// Something went wrong: a red alert instead of the tick (the PWA's toastError).
    var problem = false
    /// It took an older Undo in: "Undo all", newest first.
    var all = false
    /// When it goes (PILL_MS: a problem a little longer to read, Undo longer to reach it).
    var until = Date()
    static let seconds = (done: 3.0, problem: 4.0, undo: 6.0)
    static func == (a: Toast, b: Toast) -> Bool { a.id == b.id && a.until == b.until }
}

/// The just-finished workout's recap, and what it earned beyond the recap's own numbers.
struct Finished: Identifiable {
    let id: String
    let xp: Int
    let level: Int
    let leveledUp: Bool
    /// Muscles that reached a new rank, as "Chest → Strong".
    let rankUps: [String]
}

/// The app's state: the training data (saved to this device after every change) and what's on screen.
@Observable
final class AppModel {
    private(set) var training: Training
    /// Why the saved copy couldn't be read, if it couldn't. The app then starts empty without overwriting it.
    private(set) var loadError: String?
    var confirm: Confirm? { didSet { MainActor.assumeIsolated { Sheets.shared.follow() } } }
    /// The swap picker's Today only / Always, kept while the app runs as the PWA keeps it on the workout.
    var swapToday = true
    var toast: Toast? { didSet { MainActor.assumeIsolated { Toasts.shared.show(toast); Sheets.shared.room = toast != nil } } }
    /// A live Undo a newer pill set aside, with the seconds it had left: it comes back when that pill goes.
    @ObservationIgnored private var aside: (toast: Toast, left: Double)?
    var tab = AppTab.home { didSet { if tab != oldValue { left() } } }
    /// Pages open over the tab, last on top.
    var pages: [Route] = [] { didSet { if pages != oldValue { left() } } }
    /// Sheets open, last on top.
    var sheets: [Presented] = [] { didSet { MainActor.assumeIsolated { Sheets.shared.follow() } } }
    /// Each open sheet's (and the question's) top edge on the screen, for the pill to sit just above.
    @ObservationIgnored var sheetTops: [UUID: CGFloat] = [:] { didSet { let moved = sheetTops.count != oldValue.count; MainActor.assumeIsolated { Toasts.shared.sheetsMoved(moved) } } }
    var workoutOpen = false { didSet { if workoutOpen != oldValue { left() } } }
    /// Today, refreshed when Track comes back on a new day, so Home's date, "Done today" and the week move on.
    private(set) var day = dayKey(nowMillis())
    var finished: Finished?
    /// The workout just finished or discarded, while its screen is taken away (AppActions.leave).
    var leaving: Session?
    /// The motion check's move on the workout screen (MotionCheck), as a tap there would make it.
    var bench: BenchMove?

    /// A tab, from the nav pill: whatever was open over the last one closes. Not `swapping` (the recap's Continue), the
    /// tab comes back as a page does: shifted in from the left.
    // Written only when they change: any write wakes every view that reads them (a tap on the chosen tab redrew all).
    func go(_ next: AppTab, swapping swaps: Bool = true) {
        if swaps { swapAt = ProcessInfo.processInfo.systemUptime }
        if tab != next { tab = next }
        if !pages.isEmpty { pages = [] }
        if leftPage != nil { leftPage = nil }
        if !sheets.isEmpty { sheets = [] }
    }
    /// When go() last ran: a screen shown just after was swapped to (it just shows), not come back to (it shifts in).
    @ObservationIgnored private var swapAt: TimeInterval = 0
    var swapping: Bool { ProcessInfo.processInfo.systemUptime - swapAt < Motion.fast }
    /// A page being built as its button is held (Shell builds it hidden, where it goes); opened, it just shows.
    var readyPage: Route?
    /// The page just gone back from, kept hidden until the screen under it has come in: torn down in the tap's frame,
    /// leaving a page was 20-45 ms late (build 130).
    var leftPage: Route?
    /// A sheet being built as its button is held; presented (as the same kind of sheet), it just comes up.
    var readySheet: Presented? { didSet { MainActor.assumeIsolated { Sheets.shared.readied() } } }
    /// The workout Start would begin, built (hidden, never saved) as Start is held: started, the workout takes its ids,
    /// so its screen is the one already built and only shows (built in the tap, Start was 53 ms late: build 132).
    var readyWorkout: Session?
    func ready(workout split: Split) {
        guard training.active == nil else { return }
        var next = training
        guard (try? next.start(split)) != nil else { return }
        readyWorkout = next.active
    }
    func open(_ route: Route) {
        // The page just gone back from, opened again: a new one, a turn later (`reopened`).
        guard !reopened(route, then: { $0.open(route) }) else { return }
        pages.append(route)
        if readyPage != nil { readyPage = nil }
        if leftPage != nil { leftPage = nil }
    }
    func ready(_ route: Route) {
        guard pages.last != route, !reopened(route, then: { $0.ready(route) }) else { return }
        if leftPage != nil { leftPage = nil }
        readyPage = route
    }
    /// The page just gone back from is opened or readied again: in its place (the same route there) it would be that
    /// same page shown again, coming in from the left, scrolled as it was left. It's taken down first, then `then` runs
    /// a turn later, when the place is free.
    private func reopened(_ route: Route, then: @escaping (AppModel) -> Void) -> Bool {
        guard leftPage == route else { return false }
        leftPage = nil
        DispatchQueue.main.async { [weak self] in if let self { then(self) } }
        return true
    }
    func ready(_ view: some View, tall: Bool = false) { readySheet = Presented(view: AnyView(view), tall: tall, kind: ObjectIdentifier(type(of: view))) }
    /// What was built for a button let go without opening it.
    func unready() {
        if readyPage != nil { readyPage = nil }
        if readySheet != nil { readySheet = nil }
        if readyWorkout != nil { readyWorkout = nil }
    }
    func back() {
        guard let left = pages.popLast() else { return }
        leftPage = left
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.settled) { [weak self] in
            if self?.leftPage == left { self?.leftPage = nil }
        }
    }
    /// Shows a sheet (it closes itself through closeSheet).
    func present(_ view: some View, tall: Bool = false) {
        if let ready = readySheet, ready.kind == ObjectIdentifier(type(of: view)) {
            sheets.append(ready)
        } else {
            sheets.append(Presented(view: AnyView(view), tall: tall, kind: ObjectIdentifier(type(of: view))))
        }
        if readySheet != nil { readySheet = nil }
    }
    func dismiss(_ id: UUID) {
        guard let index = sheets.firstIndex(where: { $0.id == id }) else { return }
        sheets.remove(at: index)
        sheetClosedAt = ProcessInfo.processInfo.systemUptime
    }
    /// When a sheet last closed: a question coming up while its dim still fades out takes over that dim (Sheet.arrive).
    @ObservationIgnored private var sheetClosedAt: TimeInterval = 0
    var sheetClosing: Bool { ProcessInfo.processInfo.systemUptime - sheetClosedAt < Motion.travel }

    private let file: TrainingFile?
    @ObservationIgnored private var canSave = true
    /// Saving happens off the main thread, in order, so typing and dragging never wait on the disk.
    @ObservationIgnored private let saver: TrainingSaver?
    @ObservationIgnored private var memo: [String: (stamp: AnyHashable, value: Any)] = [:]
    @ObservationIgnored private var memoSessions: [Session] = []
    /// -dryRun (testing on a phone with real data, and the UI tests' TRACK_SEED) or the motion test's launch: changes
    /// stay in memory and nothing is saved; the rest alert and Live Activity still run (they hold no data).
    static let dryRun = ProcessInfo.processInfo.arguments.contains("-dryRun") || testLaunch
    /// The motion test asked for this launch (MotionCheck.arm): read once and cleared, so the launch after is a normal
    /// one. The saved file isn't opened at all (init), and the test's workouts are made in memory (TestSeed).
    static let testLaunch: Bool = {
        defer { UserDefaults.standard.removeObject(forKey: testKey) }
        return UserDefaults.standard.bool(forKey: testKey)
    }()
    static let testKey = "track.motionTest"

    init(file: TrainingFile? = AppModel.testLaunch ? nil : (try? TrainingFile.standard())) {
        self.file = file
        saver = file.map { TrainingSaver(file: $0) }
        do {
            training = try file?.load() ?? Training()
            if file == nil, !Self.dryRun { loadError = "Track can’t save on this iPhone right now, so new workouts won’t be kept." }
        } catch {
            training = Training()
            canSave = false
            loadError = "Your saved workouts couldn’t be read, so they were left untouched. New changes won’t be kept until you restore a backup in Settings → Data."
        }
    }

    /// The rest's alert and Live Activity follow the data when its rest or workout changes.
    private func syncRest(_ old: Training, _ next: Training) {
        guard !benching, next.restUntil != old.restUntil || (next.active == nil) != (old.active == nil) else { return }
        if let until = next.restUntil, until > nowMillis() {
            RestAlert.schedule(at: until)
            // The ring's whole is the rest setting, as Track's own ring: after +15s or −15s it keeps its place.
            RestLive.show(until: until, seconds: max(1, next.settings.restSeconds), workout: next.active?.name ?? "Track")
        } else {
            RestAlert.cancel()
            if next.active != nil { RestLive.idle() } else { RestLive.end() }
        }
    }

    /// Changes the training data and saves it on this device. A change that throws is shown and not applied. It shows
    /// as a tap's change (Motion.tap: rows glide, new ones are uncovered); `moving` false for one that follows a finger
    /// or the keyboard (an arranged row let go, a set typed), which shows at once as the PWA's do.
    func update(moving: Bool = true, _ change: (inout Training) throws -> Void) {
        var next = training
        do { try change(&next) } catch { problem(error.localizedDescription); return }
        next.editedAt = nowMillis()
        syncRest(training, next)
        if moving { Motion.tap { training = next } } else { training = next }
        guard canSave, !Self.dryRun, !benching, let saver else { return }
        saver.save(next) { [weak self] _ in
            DispatchQueue.main.async { self?.problem("Couldn’t save on this iPhone.") }
        }
    }

    /// Going to the background: the last save finishes before iOS suspends the app (it may be ended there unseen).
    func saveBeforeSuspend() {
        guard let saver else { return }
        var task = UIBackgroundTaskIdentifier.invalid
        task = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(task); task = .invalid }
        DispatchQueue.global(qos: .userInitiated).async {
            saver.flush()
            DispatchQueue.main.async { if task != .invalid { UIApplication.shared.endBackgroundTask(task) } }
        }
    }

    /// A figure worked out from the workouts (records, achievements, levels, ranks, streaks), kept until they change,
    /// so typing a set or dragging an exercise doesn't redo them on every screen. The comparison is instant while the
    /// workouts are untouched (the same storage).
    /// `stamp` is what else it depends on that changes over time (the day, the minute, a search): a new one replaces
    /// the figure kept under `key` rather than adding another, so the store stays one figure per key.
    func derived<T>(_ key: String, at stamp: AnyHashable = 0, _ make: ([Session]) -> T) -> T {
        derived(key, of: training.sessions, at: stamp, make)
    }

    /// The same from the workouts a tab was handed (Shell's TabData: its kept copy while hidden), so working it out
    /// doesn't tie the tab to every change.
    func derived<T>(_ key: String, of sessions: [Session], at stamp: AnyHashable = 0, _ make: ([Session]) -> T) -> T {
        if memoSessions != sessions {
            memo = [:]
            memoSessions = sessions
        }
        if let stored = memo[key], stored.stamp == stamp, let value = stored.value as? T { return value }
        let value = make(sessions)
        memo[key] = (stamp, value)
        return value
    }

    /// Each exercise's past bests for the live record check.
    var bests: RecordBests { derived("bests") { RecordBests($0) } }

    /// The saved copy that couldn't be read, to export as it is.
    var unreadableFile: URL? { canSave ? nil : file?.url }

    /// Replaces everything with a backup (the website's backup file, or one exported here). An unreadable copy is
    /// moved aside first, so saving can resume without destroying it.
    func restore(_ backup: Training) {
        if !canSave, (try? file?.setAside()) != nil {
            canSave = true
            loadError = nil
        }
        update { $0 = backup }
        workoutOpen = false
    }

    /// While the motion check runs: the training is a copy, never saved, and the rest alert and Live Activity are left
    /// as they were.
    @ObservationIgnored private(set) var benching = false

    /// Starts the motion check on a copy of the training (saving and the rest's alerts stop) and hands back the real one.
    func beginBench() -> Training {
        benching = true
        return training
    }

    /// Ends it: the real training back as it was, saving on again.
    func endBench(_ kept: Training) {
        training = kept
        benching = false
    }

    /// The PWA's notify: a newer Undo takes the older in (Undo all); a done pill sets a live Undo aside.
    func show(_ text: String, undo: (() -> Bool)? = nil) {
        var next = Toast(text: text, undo: undo)
        if let undo {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if let older = (toast?.undo != nil ? toast : nil) ?? aside?.toast, let restore = older.undo {
                (next.undo, next.all, aside) = ({ undo() && restore() }, true, nil)
            }
        } else { setAside() }
        present(next, undo == nil ? Toast.seconds.done : Toast.seconds.undo)
    }

    func problem(_ text: String) {
        setAside()
        present(Toast(text: text, problem: true), Toast.seconds.problem)
    }

    private func setAside() {
        if let live = toast, live.undo != nil { aside = (live, max(0, live.until.timeIntervalSinceNow)) }
    }

    private func present(_ next: Toast, _ seconds: Double) {
        var next = next
        next.until = .now + seconds
        toast = next
    }

    /// Its time is up or it was dismissed: an Undo set aside comes back, for at least a done pill's time.
    func endToast(_ id: UUID) {
        guard toast?.id == id else { return }
        if let back = aside { aside = nil; present(back.toast, max(back.left, Toast.seconds.done)) } else { toast = nil }
    }

    /// Undo: back as it was, or "Can’t undo now."
    func undo(_ shown: Toast) {
        guard toast == shown, let undo = shown.undo else { return }
        toast = nil
        if !undo() { problem("Can’t undo now.") }
    }

    /// A pill shown on the screen left goes with it (the PWA's leftAt), with any Undo set aside.
    private func left() {
        aside = nil
        toast = nil
    }

    func refreshDay() { if dayKey(nowMillis()) != day { day = dayKey(nowMillis()) } }

    // MARK: Workouts

    func start(_ split: Split, carryOver: Bool = true) {
        let ready = readyWorkout
        update { training in
            try training.start(split, carryOver: carryOver)
            if let ready, var started = training.active, Self.adopt(ready, into: &started) { training.active = started }
        }
        if readyWorkout != nil { readyWorkout = nil }
        if training.active != nil { workoutOpen = true }
    }

    /// The started workout takes the readied one's ids when it's the same workout (the same exercises, as many sets
    /// each): its numbers are the started one's, worked out now.
    private static func adopt(_ ready: Session, into started: inout Session) -> Bool {
        guard ready.splitId == started.splitId, ready.exercises.map(\.id) == started.exercises.map(\.id),
              ready.exercises.map(\.sets.count) == started.exercises.map(\.sets.count) else { return false }
        started.id = ready.id
        for e in started.exercises.indices {
            for s in started.exercises[e].sets.indices { started.exercises[e].sets[s].id = ready.exercises[e].sets[s].id }
        }
        return true
    }

    /// Starts a past workout again with its own numbers.
    func repeatWorkout(_ session: Session) {
        pages.removeAll { if case .session = $0 { true } else { false } }
        start(Split(id: session.splitId, name: session.name, exercises: session.exercises), carryOver: false)
    }

    /// Logs a set as typed (`typed`: its fields, empty ones taking their grey target), or un-logs it (one that just
    /// logged itself too). Logging starts the rest timer.
    func toggle(_ typed: TrainingSet, in exerciseId: String) {
        let had = training.active?.exercises.first { $0.id == exerciseId }?.sets ?? []
        var started = false
        update { training in
            let body = bodyOnly(training.active?.exercises.first { $0.id == exerciseId }?.name ?? "")
            try training.updateActiveThrowing(exercise: exerciseId) { exercise in
                guard let index = exercise.sets.firstIndex(where: { $0.id == typed.id }) else { return }
                if exercise.sets[index].done { exercise.sets[index].done = false; return }
                exercise.sets[index] = try typed.toggledDone(bodyweight: body, unit: training.settings.unit)
                started = true
            }
            if started { training.startRest() }
        }
        if started { adjusted(typed.id, in: exerciseId, had: had) }
    }

    /// Done with the body alone: by name, or a name whose newest workout logged it at 0 kg only.
    func bodyOnly(_ name: String) -> Bool { LiftTable.isBodyweight(name) || logged.contains(LiftTable.nameKey(name)) }
    private var logged: Set<String> { derived("body") { Suggest.loggedBodyOnly($0) } }

    /// Each set's grey target (Settings › Suggest weights): last time's set moved by the rule, nil once done.
    func targets(_ exercise: Exercise) -> [TrainingSet?] {
        guard let from = suggesting(exercise) else { return exercise.sets.map { _ in nil } }
        return Suggest.targets(exercise, last: from.last, step: from.step, adapt: training.settings.adapt == true, repsOnly: from.repsOnly)
    }

    /// Why a set's target is what it is (a tap on its Last): nil when it has none.
    func why(_ exercise: Exercise, _ index: Int) -> [(name: String, value: String)]? {
        guard let from = suggesting(exercise), let target = targets(exercise)[index], let last = Suggest.lastOf(exercise, index, last: from.last) else { return nil }
        return Suggest.why(last: last, target: target, step: from.step, repsOnly: from.repsOnly, unit: training.settings.unit)
    }

    /// What an exercise's targets come from, with suggested numbers on.
    private func suggesting(_ exercise: Exercise) -> (last: Exercise?, step: Double, repsOnly: Bool)? {
        guard training.settings.suggest == true, let active = training.active else { return nil }
        let previous = derived("previous", at: active.splitId) { _ in training.latestSession(of: active.splitId) }
        // No weight to add: a move done with the body alone, or a 0 kg name with no bodyweight share.
        let repsOnly = LiftTable.isBodyOnly(exercise.name) || (logged.contains(LiftTable.nameKey(exercise.name)) && !LiftTable.isBodyweight(exercise.name))
        return (training.last(exercise, previous: previous), step(exercise.name), repsOnly)
    }

    /// The exercise's weight step: the one chosen for it, else the smallest gap logged.
    func step(_ name: String) -> Double {
        training.settings.steps?[LiftTable.nameKey(name)] ?? derived("step", at: exerciseKey(name)) { Suggest.weightStep($0, name) }
    }

    /// Auto-adjust: a set just logged with nothing left, or a very easy one, moves the sets still to do; say so once, and
    /// only when a set's grey target really moved (not the other side of the same set, nor one whose weight is typed).
    func adjusted(_ setId: String, in exerciseId: String, had: [TrainingSet]) {
        guard training.settings.adapt == true, let exercise = training.active?.exercises.first(where: { $0.id == exerciseId }),
              let at = exercise.sets.firstIndex(where: { $0.id == setId }) else { return }
        let rir = exercise.sets[at].rir ?? Suggest.aim
        guard let way = rir <= Suggest.hard ? "lighter" : rir >= Suggest.easy ? "heavier" : nil else { return }
        var before = exercise
        before.sets = had
        let now = targets(exercise), then = targets(before)
        let moved = exercise.sets.indices.contains { index in
            index > at && !exercise.sets[index].done && exercise.sets[index].kg == nil && now[index] != nil
                && now[index]?.kg != (then.indices.contains(index) ? then[index]?.kg : nil)
        }
        if moved { show("Next sets \(way).") }
    }
}
