import SwiftUI
import QuartzCore
import os
import TrackCore

/// The motion test. Hold Version (Settings › About): the next launch opens no saved file, starts on 600 made-up
/// workouts (TestSeed) that are never saved (AppModel.testLaunch), and runs this; the launch after is a normal one.
/// Each step calls what its tap or drag calls; a drag gets its finger's distance frame by frame. Every step runs 5
/// times: the first (cold) doesn't count, and it passes with no late frame in the 4 after. Failing steps run once more
/// with the main thread sampled (Sampler). The results show in a sheet, with Copy.
@MainActor
final class MotionCheck {
    private(set) static var running = false
    /// -dryRun -motionCheck too: the same test, from the launch arguments.
    static let onLaunch = AppModel.testLaunch || AppModel.dryRun && ProcessInfo.processInfo.arguments.contains("-motionCheck")
    private static let log = Logger(subsystem: "Track", category: "motion")
    private let model: AppModel
    private let meter = Meter()
    private var names: [String] = []
    private var runs: [String: [Run]] = [:]
    private var found: [String: Sampler.Found] = [:]
    private var sampling = false
    /// ms from the process starting to the first screen, at this launch (TrackApp).
    static var launch: Int?
    private static let rounds = 5
    /// A frame more than this after the one before is late (s): 60 Hz is 16.7 ms.
    private static let late = 0.018

    /// One run of a step: late frames, the longest gap between frames, and the change to its first commit (ms).
    struct Run { let late: Int, worst: Int, first: Int }

    private init(_ model: AppModel) { self.model = model }

    /// Hold Version: the next launch is the test.
    static func arm(_ model: AppModel) {
        UserDefaults.standard.set(true, forKey: AppModel.testKey)
        model.show("Reopen Track to test")
    }

    static func run(_ model: AppModel) {
        guard !running else { return }
        running = true
        Task { @MainActor in
            let check = MotionCheck(model)
            for _ in 0..<rounds { await check.round() }
            let failing = Set(check.rows.filter { !$0.pass }.map(\.name))
            if !failing.isEmpty {
                Sampler.install(always: true)
                check.sampling = true
                await check.round()
                Sampler.uninstall()
                check.found = check.found.filter { failing.contains($0.key) }
            }
            check.meter.stop()
            running = false
            let rate = keyWindow?.screen.maximumFramesPerSecond ?? 60
            log.log("motion done: \(check.rows.count) steps at \(rate) Hz")
            model.present(MotionResults(rows: check.rows, rate: rate), tall: true)
        }
    }

    private var rows: [MotionRow] {
        names.map { MotionRow(name: $0, runs: Array((runs[$0] ?? []).dropFirst()), found: found[$0]) }
    }

    /// Every step once, on a copy of the training as the test began (AppModel.beginBench: nothing saved).
    private func round() async {
        let kept = model.beginBench()
        await all()
        model.bench = nil; model.sheets = []; model.workoutOpen = false
        model.endBench(kept)
        model.go(.home)
        await Self.pause(Motion.travel)
    }

    /// One step: from the change until it settled, every gap between frames and when its first frame was committed.
    private func step(_ name: String, settle: Double = Motion.travel + tail, ready: (() -> Void)? = nil, _ change: () async -> Void) async {
        if !names.contains(name) { names.append(name) }
        // As a finger does: what the button opens is readied as it's held, a tap's time before the tap (Readies).
        if let ready {
            ready()
            await Self.pause(Self.held)
        }
        await Self.pause(Self.tail)
        _ = meter.take()
        Sampler.begin(name, for: settle)
        var first = 0
        let start = CACurrentMediaTime()
        // After Core Animation's commit (its observer comes before the last order): the change's first frame handed over.
        let commit = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, false, CFIndex.max) { _, _ in
            first = Int(((CACurrentMediaTime() - start) * 1000).rounded())
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), commit, .commonModes)
        await change()
        await Self.pause(settle)
        let gaps = meter.take()
        let run = Run(late: gaps.filter { $0 > Self.late }.count, worst: Int(((gaps.max() ?? 0) * 1000).rounded()), first: first)
        runs[name, default: []].append(run)
        if sampling {
            await Self.pause(Self.reported)
            found[name] = Sampler.found.removeValue(forKey: name)
        }
        Self.log.log("motion \(name, privacy: .public): \(run.late) late, worst \(run.worst) ms, first \(run.first) ms")
    }

    /// `readied` where the app's button readies it (Readies).
    private func sheet<V: View>(_ name: String, tall: Bool = false, _ make: @escaping () -> V) async {
        await step("\(name) opens", ready: { self.model.ready(make(), tall: tall) }) { model.present(make(), tall: tall) }
        await step("\(name) closes") { if let id = model.sheets.last?.id { model.dismiss(id) } }
    }

    /// A finger moving for `seconds`: `each` gets how far along it is (0 to 1) on every frame, and 1 at the end.
    private func drag(_ each: @escaping (CGFloat) -> Void) async {
        let start = CACurrentMediaTime()
        meter.each = { each(CGFloat(min(1, (CACurrentMediaTime() - start) / Self.dragging))) }
        await Self.pause(Self.dragging)
        meter.each = nil
        each(1)
    }

    /// Before each step and after its move: what the one before left settles.
    private static let tail = 0.2
    /// A tap's time from finger down to up (~100-150 ms), with a readied page or sheet.
    private static let held = 0.12
    /// How long the sampler takes to report a window.
    private static let reported = 0.25
    /// The keyboard's move and a moment after.
    private static let keyboard = 1.2
    /// A finger's drag from touch to let go.
    private static let dragging = 0.3
    /// Back swipes let go at these shares of the screen's width.
    private static let swipes: [CGFloat] = [0.2, 0.6]
    /// A set row's swipe left (pt), as the History list's scroll and the sheet's pull are shares of the screen.
    private static let swipe: CGFloat = 120
    private static let pull: CGFloat = 0.5, scrolled: CGFloat = 1.5
    private static let query = "Bench"

    private static func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    private func all() async {
        let screen = keyWindow?.bounds.size ?? .zero
        // 1-7: the workout.
        guard let split = model.training.splits.first(where: { $0.exercises.count > 1 }) else { return }
        await step("Start workout", settle: Self.keyboard, ready: { self.model.ready(workout: split) }) { model.start(split) }
        guard let cards = model.training.active?.exercises, cards.count > 1, cards[0].sets.count > 2 else { return }
        let sets = cards[0].sets.map(\.id)
        model.update(moving: false) { training in training.updateActive(exercise: cards[0].id) { exercise in Self.fill(&exercise, only: sets[0]) } }
        await step("Tick set 1") { row(sets[0])?.benchTap() }
        await step("Set 2 kg, keyboard up", settle: Self.keyboard) { model.bench = .focus("\(sets[1]).kg") }
        await step("Keyboard down", settle: Self.keyboard) { model.bench = .focus(nil) }
        await step("Swipe set 3") { row(sets[2])?.benchSwipe(-Self.swipe) }
        await step("Delete set 3") { row(sets[2])?.benchTap() }
        await step("Open card 2") { model.bench = .card(cards[1].id) }
        await step("Card 2 options") { model.present(ExerciseOptions(exerciseId: cards[1].id)) }
        await step("Options swiped down") {
            await drag { MotionCheck.pull(screen.height * Self.pull * $0) }
            MotionCheck.pull(nil)
        }
        for share in Self.swipes {
            if !model.workoutOpen { model.workoutOpen = true; await Self.pause(Motion.travel + Self.tail) }
            await step("Back swipe \(Int(share * 100))%") { if BackPan.goes(screen.width * share, 0) { model.workoutOpen = false } }
        }
        // History, Progress, a tab and the picker.
        await step("Tab History") { model.go(.history) }
        let field = Self.find(UITextField.self)
        _ = field?.becomeFirstResponder()
        await Self.pause(Self.keyboard)
        await step("History search") { field?.insertText(Self.query) }
        if let field { field.selectedTextRange = field.textRange(from: field.beginningOfDocument, to: field.endOfDocument) }
        field?.deleteBackward()
        _ = field?.resignFirstResponder()
        await Self.pause(Self.keyboard)
        await step("History month") { MonthGrid.bench("History", .month(-1)) }
        if let scroll = Self.scroller(of: field) {
            let top = scroll.contentOffset.y, far = min(screen.height * Self.scrolled, scroll.contentSize.height - scroll.bounds.height)
            await step("History scroll") { await drag { scroll.contentOffset.y = top + far * $0 } }
            scroll.contentOffset.y = top
        }
        await step("Tab Progress") { model.go(.progress) }
        let segs = ["Period", "Measure", "Sort exercises"]
        for seg in segs { await step(seg) { MotionCheck.tap(seg, by: 1) } }
        for seg in segs { MotionCheck.tap(seg, by: -1) }
        await Self.pause(Motion.travel)
        await step("Tab Home") { model.go(.home) }
        await sheet("Picker", tall: true) { ExercisePicker { _ in } }
    }

    /// The set's row on screen.
    private func row(_ id: String) -> SetRowView? { Self.find(SetRowView.self) { $0.benchSet == id } }

    private static func find<T: UIView>(_ type: T.Type, _ match: (T) -> Bool = { _ in true }) -> T? {
        func look(_ view: UIView) -> T? {
            if let found = view as? T, match(found) { return found }
            for sub in view.subviews { if let found = look(sub) { return found } }
            return nil
        }
        guard let window = keyWindow else { return nil }
        return look(window)
    }

    private static func scroller(of view: UIView?) -> UIScrollView? {
        view.flatMap { $0 as? UIScrollView ?? scroller(of: $0.superview) }
    }

    /// The top sheet pulled down this far by the test's finger, nil to let go (SheetBox).
    static let pulled = Notification.Name("MotionCheck.pulled")
    static func pull(_ y: CGFloat?) { NotificationCenter.default.post(name: pulled, object: y) }
    /// The choice `by` places along in the Seg with this label, as its tap (Seg).
    static let tapped = Notification.Name("MotionCheck.tapped")
    static func tap(_ label: String, by: Int) { NotificationCenter.default.post(name: tapped, object: (label, by)) }

    /// Numbers in a set so it can be marked done; ones already typed stay.
    nonisolated private static func fill(_ exercise: inout Exercise, only id: String) {
        for index in exercise.sets.indices where exercise.sets[index].id == id {
            exercise.sets[index].kg = exercise.sets[index].kg ?? 20
            exercise.sets[index].reps = exercise.sets[index].reps ?? 8
        }
    }
}

/// A step's warm runs and, failing, where the main thread's time went in its sampled run.
struct MotionRow: Identifiable {
    let id = UUID()
    let name: String
    let runs: [MotionCheck.Run]
    let found: Sampler.Found?
    var pass: Bool { runs.allSatisfy { $0.late == 0 } }
    var summary: String {
        let late = runs.map(\.late).reduce(0, +), worst = runs.map(\.worst).max() ?? 0, first = runs.map(\.first).max() ?? 0
        return "\(pass ? "PASS" : "FAIL") · \(late) late · worst \(worst) ms · first \(first) ms"
    }
    var cause: String? {
        guard let found else { return nil }
        let ours: [String] = found.ours.prefix(Self.shown).map { "\($0.0) \($0.1)" }
        return "Busy \(found.busy) ms: \(ours.joined(separator: ", "))"
    }
    var text: String {
        guard let cause else { return "\(name): \(summary)" }
        return "\(name): \(summary)\(dot)\(cause)"
    }
    private static let shown = 3
}

/// Every frame's gap from the one before (s), while the test runs.
@MainActor
private final class Meter: NSObject {
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var gaps: [Double] = []
    /// On every frame: the test's finger.
    var each: (() -> Void)?

    override init() {
        super.init()
        link = Refresh.link(self, #selector(tick)) // the screen's full rate
    }

    @objc private func tick(_ link: CADisplayLink) {
        if last > 0 { gaps.append(link.timestamp - last) }
        last = link.timestamp
        each?()
    }

    func take() -> [Double] {
        defer { gaps = [] }
        return gaps
    }

    /// The link holds the meter until stopped.
    func stop() { link?.invalidate() }
}

/// The motion test's results: a line a step, and Copy.
struct MotionResults: View {
    @Environment(AppModel.self) private var model
    let rows: [MotionRow]
    let rate: Int

    var body: some View {
        SheetFrame(title: "Motion test", subtitle: "\(rows.filter(\.pass).count) of \(rows.count) pass\(dot)\(rate) Hz") {
            RowCard {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 0) {
                        Row(title: row.name, value: row.summary, color: row.pass ? Palette.muted : Palette.danger)
                        if let cause = row.cause {
                            Text(cause).type(.t12).foregroundStyle(Palette.muted)
                                .padding([.horizontal, .bottom], Space.s4).padding(.top, -Space.s2)
                        }
                    }
                }
            }
            .padding(.top, Space.s3)
            Button("Copy") { UIPasteboard.general.string = report; model.show("Copied") }
                .buttonStyle(PrimaryStyle())
                .padding(.top, Space.s4)
        }
    }

    /// The results as text, with the phone and build.
    private var report: String {
        var system = utsname()
        uname(&system)
        let device = withUnsafeBytes(of: system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        var head = "Track \(SettingsScreen.version) motion test · \(device) iOS \(UIDevice.current.systemVersion) · \(rate) Hz"
        if let launch = MotionCheck.launch { head += " · launch \(launch) ms" }
        return ([head] + rows.map(\.text)).joined(separator: "\n")
    }
}
