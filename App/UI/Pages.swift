import SwiftUI
import UIKit

/// The app's screens (the PWA's routes) in a navigation controller with its bar hidden, each in a hosting controller of
/// its own: the tabs at the bottom, the pages opened over them (or the workout, or the recap after one). A page comes
/// in from Space.s6 to the right as it fades in; going back, the screen under comes in from Space.s6 to the left. Both
/// run on Core Animation from the frame after the change, and UIKit's part is over at once, so the next can come. A
/// swipe right from anywhere takes the page with the finger, the screen it returns to coming in from beneath out of a
/// shade (the PWA's edge-back.ts), and goes back when let go past a third of the way or flicked.
@MainActor final class Pages: NSObject, UINavigationControllerDelegate, UIViewControllerAnimatedTransitioning, UIGestureRecognizerDelegate {
    static let shared = Pages()
    let nav = UINavigationController()
    private weak var model: AppModel?
    /// The workout kept for later (and built as Start is held) and the page built as its button is held, each waiting
    /// off the screen's edge in the window (Neon L), so showing it is only its move.
    private var kept: Page?
    private var ready: Page?
    private var swipe: UIPercentDrivenInteractiveTransition?
    /// The move's way: back (a pop) comes in from the left.
    private var back = false
    /// Let go past this share of the width, or faster than this (pt/s), a swipe goes back (GO_DRAG, GO_FLICK).
    private static let goShare: CGFloat = 1 / 3, goFlick: CGFloat = 500
    /// The screen beneath a swipe: how far left it starts (its width's share) and how dark (--back-depth, --back-shade).
    private static let depth: CGFloat = 0.3, shade: CGFloat = 0.4
    /// An arrange grip held (ArrangeList): its drag is the finger's, whichever way it goes.
    static var holding = false

    /// Let go this far right at this speed, a swipe goes back (the motion check's too).
    static func goes(_ x: CGFloat, _ speed: CGFloat) -> Bool { x > (keyWindow?.bounds.width ?? 0) * goShare || speed > goFlick }

    enum Screen: Hashable { case tabs, page(Route), workout, complete }

    func start(_ model: AppModel) {
        guard self.model == nil else { return }
        self.model = model
        nav.setNavigationBarHidden(true, animated: false)
        nav.delegate = self
        nav.view.backgroundColor = .clear
        nav.interactivePopGestureRecognizer?.isEnabled = false
        let pan = UIPanGestureRecognizer(target: self, action: #selector(pull))
        pan.delegate = self
        nav.view.addGestureRecognizer(pan)
        nav.setViewControllers([Page(.tabs, model)], animated: false)
        follow()
    }

    /// The model's screens changed: the stack follows, a step forward or back moving, anything else at once.
    func follow() {
        guard let model, swipe == nil, nav.transitionCoordinator == nil else { return }
        readied()
        let want = Self.want(model)
        let have = nav.viewControllers.compactMap { $0 as? Page }
        guard want != have.map(\.screen) else { return }
        let stack = want.enumerated().map { index, screen in
            index < have.count && have[index].screen == screen ? have[index] : take(screen) ?? Page(screen, model)
        }
        // Pages dropped from under the top wait off the screen no more (the top one UIKit takes away after its move).
        for gone in have.dropLast() where !stack.contains(gone) { gone.view.removeFromSuperview() }
        nav.setViewControllers(stack, animated: !model.swapping)
        if let top = stack.last, model.bar != top.bar { model.bar = top.bar }
    }

    /// The screens the model asks for, the shown one last.
    static func want(_ model: AppModel) -> [Screen] {
        [.tabs] + (model.workoutOpen ? [.workout] : model.finished != nil ? [.complete] : model.pages.map { .page($0) })
    }

    /// The page or workout readied (model.readyPage, model.readyWorkout) changed.
    func readied() {
        guard let model else { return }
        if let ready, ready.screen != model.readyPage.map({ .page($0) }) { ready.view.removeFromSuperview(); self.ready = nil }
        if let route = model.readyPage, ready == nil { ready = Page(.page(route), model); park(ready!) }
        let shown = nav.viewControllers.contains { ($0 as? Page)?.screen == .workout }
        if (model.readyWorkout != nil || model.training.active != nil) && kept == nil && !shown { kept = Page(.workout, model); park(kept!) }
        if model.training.active == nil && model.readyWorkout == nil, let gone = kept { gone.view.removeFromSuperview(); kept = nil }
    }

    private func take(_ screen: Screen) -> Page? {
        for waiting in [ready, kept] where waiting?.screen == screen {
            if waiting === ready { ready = nil } else { kept = nil }
            waiting?.view.removeFromSuperview()
            return waiting
        }
        return nil
    }

    /// The screen just left: one still under the top (or the workout kept for later) waits off the screen, so coming
    /// back to it is only its move. Taken out of the window and put back, a screen re-attached all of itself first
    /// (15-42 ms: build 121-122).
    private func left(_ page: UIViewController?) {
        guard let page = page as? Page, let model else { return }
        if page.screen == .workout, model.training.active != nil, !model.workoutOpen, kept == nil { kept = page }
        if nav.viewControllers.contains(page) || page === kept { park(page) }
    }

    /// Built and laid out off the screen's right edge, behind what shows.
    private func park(_ page: Page) {
        let screen = keyWindow?.bounds ?? nav.view.bounds // the nav isn't laid out yet as the app starts
        page.view.frame = screen.offsetBy(dx: screen.width, dy: 0)
        page.view.accessibilityElementsHidden = true
        nav.view.insertSubview(page.view, at: 0)
        page.view.layoutIfNeeded()
    }

    // MARK: The move

    func navigationController(_ nav: UINavigationController, animationControllerFor operation: UINavigationController.Operation,
                              from: UIViewController, to: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        back = operation == .pop
        return self
    }

    func navigationController(_ nav: UINavigationController, interactionControllerFor animator: UIViewControllerAnimatedTransitioning) -> UIViewControllerInteractiveTransitioning? { swipe }

    func navigationController(_ nav: UINavigationController, didShow shown: UIViewController, animated: Bool) { follow() }

    func transitionDuration(using context: UIViewControllerContextTransitioning?) -> TimeInterval { swipe == nil ? 0 : Motion.fast }

    func animateTransition(using context: UIViewControllerContextTransitioning) {
        guard let from = context.view(forKey: .from), let to = context.view(forKey: .to), let toPage = context.viewController(forKey: .to) else { return }
        to.frame = context.finalFrame(for: toPage)
        to.accessibilityElementsHidden = false
        if let swipe { return beneath(context, from, to, swipe) }
        context.containerView.addSubview(to)
        context.completeTransition(true)
        left(context.viewController(forKey: .from))
        guard !Motion.still else { return Moves.travel {} } // the cross-fade
        // The shift is added on the layer, never the view's transform: a layout pass setting the frame meanwhile kept it.
        let shift = CABasicAnimation(keyPath: "position.x")
        (shift.fromValue, shift.toValue, shift.isAdditive, shift.duration) = (back ? -Space.s6 : Space.s6, 0, true, Motion.travel)
        shift.timingFunction = CAMediaTimingFunction(controlPoints: Float(Motion.curve.start.x), Float(Motion.curve.start.y), Float(Motion.curve.end.x), Float(Motion.curve.end.y))
        UIView.performWithoutAnimation { to.alpha = 0 }
        NextFrame.run { to.layer.add(shift, forKey: "travel"); Moves.travel { to.alpha = 1 } }
    }

    /// The swipe's move, linear under the finger: the page goes right with a shadow on its edge, the screen beneath
    /// comes in from the left out of its shade.
    private func beneath(_ context: UIViewControllerContextTransitioning, _ from: UIView, _ to: UIView, _ swipe: UIPercentDrivenInteractiveTransition) {
        let width = context.containerView.bounds.width, shade = UIView(frame: context.containerView.bounds)
        shade.backgroundColor = UIColor(Palette.scrim).withAlphaComponent(1)
        shade.alpha = Self.shade
        context.containerView.insertSubview(to, belowSubview: from)
        context.containerView.insertSubview(shade, belowSubview: from)
        to.transform = CGAffineTransform(translationX: -width * Self.depth, y: 0)
        from.layer.shadowColor = UIColor.black.cgColor
        from.layer.shadowOpacity = Float(Self.shade)
        from.layer.shadowRadius = Space.s6 / 2
        from.layer.shadowOffset = CGSize(width: -Space.s2, height: 0)
        from.layer.shadowPath = UIBezierPath(rect: from.bounds).cgPath
        UIView.animate(withDuration: Motion.fast, delay: 0, options: .curveLinear) {
            from.transform = CGAffineTransform(translationX: width, y: 0)
            to.transform = .identity
            shade.alpha = 0
        } completion: { _ in
            let went = !context.transitionWasCancelled
            shade.removeFromSuperview()
            from.transform = .identity
            from.layer.shadowOpacity = 0
            to.transform = .identity
            context.completeTransition(went)
            if went { self.left(context.viewController(forKey: .from)) }
        }
    }

    // MARK: The swipe

    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let pan = gesture as? UIPanGestureRecognizer, !Self.holding, swipe == nil, nav.transitionCoordinator == nil,
              let top = nav.topViewController as? Page, top.screen != .tabs, top.screen != .complete else { return false }
        let speed = pan.velocity(in: pan.view)
        return speed.x > abs(speed.y)
    }

    /// A row's or a segment's own sideways drag comes first (SidewaysPan: an armed row's swipe right disarms it).
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRequireFailureOf other: UIGestureRecognizer) -> Bool {
        other.delegate is SidewaysPan.Coordinator
    }

    /// Alongside the page's scroll, which never waits for it (owner: lowest touch latency).
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        other.view is UIScrollView
    }

    @objc private func pull(_ pan: UIPanGestureRecognizer) {
        let width = nav.view.bounds.width, x = max(0, pan.translation(in: nav.view).x)
        switch pan.state {
        case .began:
            swipe = UIPercentDrivenInteractiveTransition()
            nav.popViewController(animated: true)
        case .changed:
            swipe?.update(x / width)
        case .ended, .cancelled:
            guard let swipe else { return }
            let done = x / width, going = pan.state == .ended && Self.goes(x, pan.velocity(in: nav.view).x)
            // The rest of the way takes the whole --motion-fast on the app's curve, as the PWA's release.
            swipe.timingCurve = UICubicTimingParameters(controlPoint1: Motion.curve.start, controlPoint2: Motion.curve.end)
            swipe.completionSpeed = max(0.01, going ? 1 - done : done)
            self.swipe = nil
            if going { swipe.finish(); wentBack() } else { swipe.cancel() }
        default: break
        }
    }

    /// The swipe went back: as the screen's back button (Keep for later on the workout).
    private func wentBack() {
        nav.view.endEditing(true)
        guard let model, let top = model.pages.last.map(Screen.page) ?? (model.workoutOpen ? .workout : nil) else { return }
        if top == .workout { model.keepForLater() } else { model.back() }
    }
}

/// One screen, its hosting controller a child (as a tab's, Stage): pushed itself, a page never redrew for its own state
/// (Edit, a row's open: tours 114-115). Its view is given once: shown only while it's the model's top screen, so a
/// change elsewhere (a set typed, a toast) doesn't redraw it while it's covered (Calm).
final class Page: UIViewController {
    let screen: Pages.Screen
    /// Its floating bar's height (Pages gives the top one's to the toast).
    private(set) var bar: CGFloat = 0
    private let host = UIHostingController(rootView: AnyView(EmptyView()))

    init(_ screen: Pages.Screen, _ model: AppModel) {
        self.screen = screen
        super.init(nibName: nil, bundle: nil)
        host.rootView = AnyView(Calm(model: model, screen: screen) { Self.content(screen, model) }.onPreferenceChange(FloatingBar.self) { [weak self] bar in
            self?.bar = bar
            if Pages.want(model).last == screen, model.bar != bar { model.bar = bar }
        })
        host.view.backgroundColor = .clear
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    required init?(coder: NSCoder) { nil }

    @ViewBuilder private static func content(_ screen: Pages.Screen, _ model: AppModel) -> some View {
        switch screen {
        case .tabs: Tabs()
        case .workout: WorkoutScreen()
        case .complete: if let finished = model.finished { CompleteScreen(finished: finished) }
        case .page(let route):
            switch route {
            case .split(let id): SplitScreen(splitId: id)
            case .lift(let name): LiftScreen(name: name)
            case .session(let id): SessionScreen(sessionId: id)
            case .settings: SettingsScreen()
            case .recap(let year, let month): MonthRecapScreen(year: year, month: month)
            }
        }
    }
}

/// The navigation controller in SwiftUI's tree (Shell).
struct PagesView: UIViewControllerRepresentable {
    let model: AppModel
    func makeUIViewController(context: Context) -> UINavigationController { Pages.shared.start(model); return Pages.shared.nav }
    func updateUIViewController(_ nav: UINavigationController, context: Context) {}
}
