import SwiftUI
import TrackCore
import UIKit

// What shows over the screen, as the PWA's: sheets (ui/parts.tsx Sheet), the question before something that can't be
// taken back (AskSheet) and the pill at the bottom (Toasts), each in UIKit. They come and go on Motion's curves (Theme).

/// A sheet or pill let go past this share of its height (or flicked as far) goes: the PWA's CLOSE_DRAG.
private let closeShare: CGFloat = 0.4

extension EnvironmentValues {
    /// Closes the sheet this view is in.
    @Entry var closeSheet: () -> Void = {}
    /// Cards in a sheet take the control fill, a step lighter than the sheet (the PWA's .sheet .card).
    @Entry var inSheet = false
}

/// The sheets and the question (model.sheets, model.confirm; the PWA's Sheet and AskSheet), each presented by UIKit over
/// the app on a presentation of its own: the SHEET surface flush to the screen's bottom (on the keyboard while it's up),
/// as wide as the screen up to the page column, as tall as what it holds up to below the status bar (SheetFrame scrolls
/// what's under its title past that; a tall one is that tall whatever it holds). It comes up from its own height below
/// as its dim fades in and goes back down the same way, both moved by Core Animation from the frame after the change;
/// a tap on the dim closes the top one.
@MainActor final class Sheets: NSObject, UIViewControllerTransitioningDelegate, UIViewControllerAnimatedTransitioning {
    static let shared = Sheets()
    fileprivate weak var model: AppModel?
    /// What's up, bottom first.
    private var up: [Sheet] = []
    /// The sheet readied as its button is held (model.readySheet): built below the screen's bottom edge, so presenting
    /// it only shows it.
    private var ready: Sheet?
    /// A present or dismiss UIKit hasn't finished: the next change waits for it.
    private var busy = false
    /// While a pill shows, the room a sheet leaves it above its top (the PWA's --room).
    var room = false { didSet { if room != oldValue { for sheet in up { (sheet.presentationController as? Presentation)?.lay(moving: true) } } } }

    func start(_ model: AppModel) {
        self.model = model
        follow()
    }

    func isTop(_ sheet: Sheet) -> Bool { up.last === sheet }

    /// The model's sheets or question changed: the closed ones go down, then new ones come up, one change at a time.
    func follow() {
        guard !busy, let model, let root = keyWindow?.rootViewController else { return }
        let want = model.sheets.map(\.id) + [model.confirm?.id].compactMap { $0 }
        var keep = 0
        while keep < up.count, keep < want.count, up[keep].id == want[keep] { keep += 1 }
        if keep < up.count {
            let going = Array(up[keep...])
            for sheet in going where !want.contains(sheet.id) { sheet.leave() }
            up.removeSubrange(keep...)
            busy = true
            // shortcut: a sheet over a closed one that stays comes up anew; nothing closes a sheet under another yet.
            (going[0].presentingViewController ?? root).dismiss(animated: true) { self.busy = false; self.follow() }
            return
        }
        guard keep < want.count else { return }
        let sheet: Sheet
        if let ready, ready.id == want[keep] {
            ready.view.removeFromSuperview()
            (sheet, self.ready) = (ready, nil)
        } else if let made = model.sheets.first(where: { $0.id == want[keep] }) {
            sheet = make(made)
        } else if let confirm = model.confirm {
            sheet = ask(confirm)
            if confirm.destructive { UINotificationFeedbackGenerator().notificationOccurred(.warning) } else { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        } else { return }
        busy = true
        // Over what a sheet's content put up (the share sheet, Files), if it's open.
        var over: UIViewController = up.last ?? root
        while let next = over.presentedViewController { over = next }
        over.present(sheet, animated: true) { self.busy = false; self.follow() }
        up.append(sheet)
    }

    /// The sheet readied as its button is held changed (model.readySheet).
    func readied() {
        guard let model, model.readySheet?.id != ready?.id else { return }
        ready?.view.removeFromSuperview()
        ready = nil
        guard let next = model.readySheet, !up.contains(where: { $0.id == next.id }), let window = keyWindow else { return }
        let sheet = make(next)
        sheet.view.frame = CGRect(x: 0, y: window.bounds.height, width: min(window.bounds.width, Size.column), height: window.bounds.height)
        window.addSubview(sheet.view)
        sheet.view.layoutIfNeeded()
        ready = sheet
    }

    private func make(_ sheet: Presented) -> Sheet {
        Sheet(id: sheet.id, tall: sheet.tall, content: sheet.view) { [weak model] in
            // The keyboard goes in the same pass as the sheet, not first and then the sheet (measured: ~20-40 ms sooner).
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            model?.dismiss(sheet.id)
        }
    }

    private func ask(_ confirm: Confirm) -> Sheet {
        Sheet(id: confirm.id, tall: false, content: AnyView(Ask(confirm: confirm))) { [weak model] in model?.confirm = nil }
    }

    func presentationController(forPresented presented: UIViewController, presenting: UIViewController?, source: UIViewController) -> UIPresentationController? {
        Presentation(presentedViewController: presented, presenting: presenting)
    }
    func animationController(forPresented presented: UIViewController, presenting: UIViewController, source: UIViewController) -> UIViewControllerAnimatedTransitioning? { self }
    func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? { self }

    /// UIKit's part is over at once: the sheet moves on its own (Sheet.arrive, Sheet.leave), so the next can come.
    func transitionDuration(using context: UIViewControllerContextTransitioning?) -> TimeInterval { 0 }
    func animateTransition(using context: UIViewControllerContextTransitioning) {
        let coming = context.viewController(forKey: .to) as? Sheet
        context.completeTransition(true)
        if let coming, coming.isBeingPresented { coming.arrive() }
    }
}

/// Where a sheet sits and its dim (Sheets).
private final class Presentation: UIPresentationController {
    let dim = UIView()
    private var top: NSLayoutConstraint?

    override func presentationTransitionWillBegin() {
        guard let container = containerView, let shown = presentedView, let sheet = presentedViewController as? Sheet else { return }
        dim.backgroundColor = UIColor(Palette.scrim)
        dim.frame = container.bounds
        dim.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        dim.addGestureRecognizer(UITapGestureRecognizer(target: sheet, action: #selector(Sheet.shut)))
        container.addSubview(dim)
        container.addSubview(shown)
        shown.translatesAutoresizingMaskIntoConstraints = false
        let wide = shown.widthAnchor.constraint(equalTo: container.widthAnchor)
        wide.priority = .defaultHigh
        let below = container.safeAreaLayoutGuide.topAnchor
        let top = sheet.tall ? shown.topAnchor.constraint(equalTo: below) : shown.topAnchor.constraint(greaterThanOrEqualTo: below)
        NSLayoutConstraint.activate([wide, top, shown.widthAnchor.constraint(lessThanOrEqualToConstant: Size.column),
                                     shown.centerXAnchor.constraint(equalTo: container.centerXAnchor), shown.bottomAnchor.constraint(equalTo: container.bottomAnchor)])
        self.top = top
        lay(moving: false)
    }

    /// Its highest top: under the status bar, and under a pill's room while one shows.
    func lay(moving: Bool) {
        top?.constant = Space.s2 + (Sheets.shared.room ? Size.row + Space.s2 : 0)
        guard moving, let container = containerView else { return }
        Moves.travel { container.layoutIfNeeded() }
    }

    override func containerViewDidLayoutSubviews() {
        super.containerViewDidLayoutSubviews()
        (presentedViewController as? Sheet)?.reportTop()
    }
}

/// One sheet (or the question) on its surface, its grab bar on top: it follows a finger down (from its scroll's top) and
/// closes when let go past 40% of its height or flicked.
final class Sheet: UIViewController, UIGestureRecognizerDelegate {
    let id: UUID
    let tall: Bool
    private let host: UIHostingController<AnyView>
    private let close: () -> Void
    private var pulled: CGFloat = 0
    private var pulling = false
    private weak var scroll: UIScrollView?

    init(id: UUID, tall: Bool, content: AnyView, close: @escaping () -> Void) {
        (self.id, self.tall, self.close) = (id, tall, close)
        let model = Sheets.shared.model
        let body = VStack(spacing: 0) {
            Capsule().fill(Palette.handle).frame(width: Size.handle.width, height: Size.handle.height)
                .frame(maxWidth: .infinity).padding(.top, Size.handleTop).padding(.bottom, Space.s3)
                .accessibilityHidden(true)
            if tall { content } else { UpToContent { content } }
        }
        .frame(width: min(keyWindow?.bounds.width ?? Size.column, Size.column))
        .frame(maxHeight: tall ? .infinity : nil, alignment: .top)
        .environment(\.closeSheet, close)
        .environment(\.inSheet, true)
        host = UIHostingController(rootView: model.map { AnyView(body.calm($0)) } ?? AnyView(body))
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .custom
        transitioningDelegate = Sheets.shared
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        let surface = RaisedView(.sheet, radius: Radius.sheet)
        surface.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        surface.frame = view.bounds
        surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(surface)
        host.view.backgroundColor = .clear
        host.sizingOptions = .intrinsicContentSize
        host.safeAreaRegions = []
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)
        NSLayoutConstraint.activate([host.view.topAnchor.constraint(equalTo: view.topAnchor), host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                                     host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor), host.view.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor)])
        view.accessibilityViewIsModal = true
        let pan = UIPanGestureRecognizer(target: self, action: #selector(pull))
        pan.delegate = self
        pan.cancelsTouchesInView = false
        view.addGestureRecognizer(pan)
        NotificationCenter.default.addObserver(self, selector: #selector(tested), name: MotionCheck.pulled, object: nil)
    }

    override func accessibilityPerformEscape() -> Bool { close(); return true }

    @objc func shut() { close() }

    /// Up from its own height below as its dim fades in (over a sheet's dim still fading out, at full at once: the two
    /// crossing let the screen behind brighten and darken again), from the frame after it's built.
    func arrive() {
        guard let dim = (presentationController as? Presentation)?.dim, let moving = view else { return }
        moving.superview?.layoutIfNeeded()
        let over = Sheets.shared.model?.sheetClosing == true
        UIView.performWithoutAnimation {
            moving.transform = CGAffineTransform(translationX: 0, y: moving.bounds.height)
            dim.alpha = over ? 1 : 0
        }
        NextFrame.run { Moves.travel { moving.transform = .identity; dim.alpha = 1 } }
    }

    /// Closed: a copy of it goes down past the screen's edge from wherever it is and its dim out, from the next frame,
    /// so UIKit is done with it at once.
    func leave() {
        guard let window = view.window, let dim = (presentationController as? Presentation)?.dim else { return }
        let copy = view.snapshotView(afterScreenUpdates: false) ?? UIView()
        copy.frame = view.layer.presentation()?.frame ?? view.frame
        dim.frame = window.bounds
        window.addSubview(dim)
        window.addSubview(copy)
        Sheets.shared.model?.sheetTops[id] = nil
        NextFrame.run {
            Moves.spring(Motion.travel, { copy.transform = CGAffineTransform(translationX: 0, y: window.bounds.height - copy.frame.minY); dim.alpha = 0 }) { _ in
                copy.removeFromSuperview()
                dim.removeFromSuperview()
            }
        }
    }

    /// Its top edge on the screen, for the pill to sit above.
    func reportTop() {
        guard isBeingDismissed == false, presentingViewController != nil else { return }
        Sheets.shared.model?.sheetTops[id] = view.center.y - view.bounds.height / 2 + pulled
    }

    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let pan = gesture as? UIPanGestureRecognizer else { return true }
        let speed = pan.velocity(in: view)
        return speed.y > abs(speed.x)
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    /// Down from the scroll's top it takes over from the scroll; outside the scroll (the grab bar, the title) at once.
    @objc private func pull(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            scroll = scroll ?? firstScroll(in: host.view)
            pulling = false
        case .changed:
            let down = pan.translation(in: view.window).y
            if !pulling {
                let atTop = scroll.map { $0.contentOffset.y <= -$0.adjustedContentInset.top } ?? true
                guard down > 0, atTop || scroll?.isDragging != true else { return }
                pulling = true
                pan.setTranslation(.zero, in: view.window)
                return
            }
            if let scroll, scroll.isDragging { scroll.contentOffset.y = -scroll.adjustedContentInset.top }
            follow(max(0, down))
        case .ended, .cancelled:
            guard pulling else { return }
            pulling = false
            let rate = UIScrollView.DecelerationRate.normal.rawValue
            letGo(ahead: pan.velocity(in: view.window).y / 1000 * rate / (1 - rate))
        default: break
        }
    }

    @objc private func tested(_ note: Notification) {
        guard Sheets.shared.isTop(self) else { return }
        if let y = note.object as? CGFloat { follow(y) } else { letGo(ahead: 0) }
    }

    private func follow(_ y: CGFloat) {
        pulled = y
        view.transform = CGAffineTransform(translationX: 0, y: y)
        reportTop()
    }

    /// Past 40% of its height (or flicked as far), it goes from where the finger left it; short, it slides back.
    private func letGo(ahead: CGFloat) {
        if pulled > view.bounds.height * closeShare || ahead > view.bounds.height * closeShare { return close() }
        pulled = 0
        reportTop()
        Moves.spring { self.view.transform = .identity }
    }

    private func firstScroll(in view: UIView) -> UIScrollView? {
        if let scroll = view as? UIScrollView { return scroll }
        return view.subviews.lazy.compactMap { self.firstScroll(in: $0) }.first
    }
}

/// The question (model.confirm): what happens, the action (green, or red when it can't be taken back) over Cancel.
private struct Ask: View {
    @Environment(AppModel.self) private var model
    let confirm: Confirm

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(confirm.title).type(.t20).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
            Text(confirm.message).type(.t14).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                .padding(.top, Space.s2)
            VStack(spacing: Space.s3) {
                // Only the question showing: one on its way out mustn't act again.
                Button(confirm.label) { guard model.confirm?.id == confirm.id else { return }; model.confirm = nil; confirm.action() }
                    .buttonStyle(PrimaryStyle(discard: confirm.destructive))
                Button("Cancel") { model.confirm = nil }.buttonStyle(SecondaryStyle(height: Size.primary))
            }
            .padding(.top, Space.s4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Space.s4).padding(.bottom, Space.s4)
    }
}

/// Its one view as tall as it would be (a scroll view: its content), but no taller than offered.
private struct UpToContent: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let view = subviews.first else { return .zero }
        let ideal = view.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? ideal.width, height: min(ideal.height, proposal.height ?? ideal.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// A sheet's head and content (the PWA's Sheet): the title (and a line under it) beside its close, an X in a small
/// grey circle (the PWA's .control.close), then the content. Only the content scrolls: the title row stays put.
struct SheetFrame<Content: View>: View {
    @Environment(\.closeSheet) private var close
    let title: String
    var subtitle: String?
    /// What stays under the title (a search and its filters): scrolled away, it slid half under the title.
    var pinned: AnyView? = nil
    /// What stays at the bottom (the PWA's sheet foot: an import's Import button).
    var foot: AnyView? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.s3) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).type(.t20).foregroundStyle(Palette.text)
                    if let subtitle { Text(subtitle).type(.t14).foregroundStyle(Palette.muted) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                Button(action: close) {
                    Icon.close.image(IconSize.small).foregroundStyle(Palette.muted)
                        .frame(width: Size.compact, height: Size.compact).raised(.control, .pill)
                        .frame(width: Size.control, height: Size.control).contentShape(Rectangle())
                }
                .buttonStyle(CardStyle())
                .accessibilityLabel("Close")
            }
            .padding(.horizontal, Space.s4)
            if let pinned { pinned.padding(.horizontal, Space.s4) }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Space.s4).padding(.bottom, Space.s4)
            }
            .scrollDismissesKeyboard(.interactively).scrollBounceBehavior(.basedOnSize)
            if let foot { foot.padding(.horizontal, Space.s4).padding(.bottom, Space.s4) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The pill at the bottom (model.toast, the PWA's Toasts): a tick when something worked, Undo when there's something to
/// bring back, an alert when something went wrong. In a window of its own over the app's, which touches pass through
/// but for the pill, it sits `above` the floating bar under it (the nav pill, the rest timer, a docked button) and just
/// above the highest sheet's top edge; while the keyboard is up it sits under the `top` bar instead, never over the row
/// being typed in. A newer one rises into the place as the older goes up by its own height; pulled away from its place
/// (down, or up at the top) past 40% of its height, or flicked, it goes.
@MainActor final class Toasts: NSObject {
    static let shared = Toasts()
    private var window: Pass?
    private weak var model: AppModel?
    /// The pill showing, and where it came in from and goes back to (the PWA's --rise).
    private var shown: (toast: Toast, host: UIHostingController<AnyView>, rise: CGFloat)?
    private var keyboard: CGFloat = 0
    private var ending: Task<Void, Never>?
    /// The floating bar under it and the gap to it (Shell).
    var above: CGFloat = 0 { didSet { if above != oldValue { place() } } }
    /// The pinned top bar (the workout's header strip, CardList), which it sits under while typing.
    weak var header: UIView?
    /// Let go this fast (pt/s) downward, it goes: the PWA's 1.2 px/ms.
    private static let flick: CGFloat = 1200

    /// Touches pass through it but for the pill; it never takes the keyboard.
    private final class Pass: UIWindow {
        override var canBecomeKey: Bool { false }
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            let hit = super.hitTest(point, with: event)
            return hit === self || hit === rootViewController?.view ? nil : hit
        }
    }

    func start(_ model: AppModel) {
        guard window == nil, let scene = UIApplication.shared.connectedScenes.first(where: { $0 is UIWindowScene }) as? UIWindowScene else { return }
        let window = Pass(windowScene: scene)
        window.windowLevel = .normal + 1
        window.rootViewController = UIViewController()
        window.isHidden = false
        (self.window, self.model) = (window, model)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardMoves), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        show(model.toast)
    }

    /// The model's toast changed (AppModel.toast).
    func show(_ toast: Toast?) {
        guard let window, let model, let root = window.rootViewController?.view else { return }
        if let toast, let shown, shown.toast.id == toast.id {
            self.shown?.toast = toast
            shown.host.rootView = pill(toast)
            return wait(toast)
        }
        ending?.cancel()
        let replacing = shown != nil
        if let going = shown {
            // Replaced, it goes the way away from the new one: up at the bottom, down at the top.
            let view = going.host.view!, away = (keyboard > 0 ? 1 : -1) * (view.bounds.height + Space.s3)
            Moves.spring({ view.transform = .init(translationX: 0, y: toast == nil ? going.rise : away); view.alpha = 0 }) { _ in
                view.removeFromSuperview(); going.host.removeFromParent()
            }
        }
        shown = nil
        guard let toast else { return }
        let host = UIHostingController(rootView: pill(toast))
        host.view.backgroundColor = .clear
        host.view.bounds.size = host.sizeThatFits(in: CGSize(width: min(Size.toast, window.bounds.width - 2 * Space.s4), height: .greatestFiniteMagnitude))
        host.view.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(pull)))
        window.rootViewController?.addChild(host)
        root.addSubview(host.view)
        host.didMove(toParent: window.rootViewController)
        let height = host.view.bounds.height
        shown = (toast, host, 0)
        let from = place(), rise = replacing ? (keyboard > 0 ? -1 : 1) * (height + Space.s3) : from
        shown?.rise = rise
        host.view.transform = .init(translationX: 0, y: rise)
        host.view.alpha = 0
        Moves.spring { host.view.transform = .identity; host.view.alpha = 1 }
        UIAccessibility.post(notification: .announcement, argument: toast.text)
        wait(toast)
    }

    /// A sheet's top moved (AppModel.sheetTops): one coming or going, on its own move; a dragged one followed as it is.
    func sheetsMoved(_ count: Bool) {
        guard shown != nil else { return }
        if count { Moves.spring(Motion.travel, { self.place() }) } else { place() }
    }

    /// Puts it in its place; returns how far off it comes in from (under the bars, or down from above at the top).
    @discardableResult private func place() -> CGFloat {
        guard let window, let view = shown?.host.view else { return 0 }
        let screen = window.bounds.height, height = view.bounds.height
        if keyboard > 0 {
            let top = header.flatMap { $0.window == nil ? nil : $0.convert($0.bounds, to: nil).maxY } ?? 0
            let y = max(top, statusBarHeight) + Space.s2
            view.center = CGPoint(x: window.bounds.midX, y: y + height / 2)
            return -(y + height)
        }
        let base = (keyboard > 0 ? keyboard + Space.s4 : floatingGap) + above
        let over = model?.sheetTops.values.min().map { screen - $0 + Space.s2 } ?? 0
        let bottom = min(max(base, over), screen - statusBarHeight - Space.s2 - height)
        view.center = CGPoint(x: window.bounds.midX, y: screen - bottom - height / 2)
        return model?.sheetTops.isEmpty ?? true ? height + bottom : -Space.s4
    }

    private func pill(_ toast: Toast) -> AnyView { AnyView(Pill(toast: toast).environment(model)) }

    /// It goes when its time is up; with VoiceOver on, an Undo waits to be reached.
    private func wait(_ toast: Toast) {
        ending?.cancel()
        guard toast.undo == nil || !UIAccessibility.isVoiceOverRunning else { return }
        ending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, toast.until.timeIntervalSinceNow)))
            if !Task.isCancelled { self?.model?.endToast(toast.id) }
        }
    }

    @objc private func keyboardMoves(_ note: Notification) {
        guard let window, let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        keyboard = max(0, window.bounds.height - end.minY)
        let length = note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0
        let curve = note.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt ?? 0
        UIView.animate(withDuration: length, delay: 0, options: UIView.AnimationOptions(rawValue: curve << 16)) { self.place() }
    }

    @objc private func pull(_ pan: UIPanGestureRecognizer) {
        guard let shown, let view = pan.view, view === shown.host.view else { return }
        // Away from its place: down at the bottom, up at the top.
        let way: CGFloat = keyboard > 0 ? -1 : 1
        let away = max(0, pan.translation(in: view.superview).y * way)
        switch pan.state {
        case .changed: view.transform = .init(translationX: 0, y: away * way)
        case .ended, .cancelled:
            if away > view.bounds.height * closeShare || pan.velocity(in: view.superview).y * way > Self.flick { model?.endToast(shown.toast.id) }
            else { Moves.spring { view.transform = .identity } }
        default: break
        }
    }
}

/// One pill's content (Toasts moves it).
private struct Pill: View {
    @Environment(AppModel.self) private var model
    let toast: Toast

    var body: some View {
        HStack(spacing: Space.s3) {
            if toast.problem {
                Icon.alert.image(IconSize.medium, bold: true).foregroundStyle(Palette.danger).accessibilityHidden(true)
            } else if toast.undo == nil {
                Icon.check.image(IconSize.medium, bold: true).foregroundStyle(Palette.accent).accessibilityHidden(true)
            }
            Text(toast.text).type(.t14).fontWeight(.semibold).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
            if toast.undo != nil {
                Button(toast.all ? "Undo all" : "Undo") { model.undo(toast) }
                    .buttonStyle(SecondaryStyle(tint: Palette.accent, height: Size.tile, hug: true))
            }
            Button { model.endToast(toast.id) } label: {
                Icon.close.image(IconSize.small).foregroundStyle(Palette.muted)
                    .frame(width: Size.compact, height: Size.compact).raised(.control, .pill)
                    .contentShape(Rectangle().inset(by: (Size.compact - Size.control) / 2))
            }
            .buttonStyle(CardStyle())
            .padding(.leading, -Space.s2)
            .accessibilityLabel("Dismiss")
        }
        .accessibilityElement(children: .contain)
        .padding(.leading, Pad.toast).padding(.trailing, Pad.toastEnd).padding(.vertical, Space.s2)
        .frame(minHeight: Size.row)
        .raised(.float, .pill)
    }
}
