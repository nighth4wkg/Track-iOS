import SwiftUI
import TrackCore
import UIKit

// What shows over the screen, as the PWA's: sheets (ui/parts.tsx Sheet), the question before something that can't be
// taken back (AskSheet) and the pill at the bottom (Toasts). They come and go on Motion's curves (Theme).

/// A sheet or pill let go past this share of its height (or flicked as far) goes: the PWA's CLOSE_DRAG.
private let closeShare: CGFloat = 0.4

extension EnvironmentValues {
    /// Closes the sheet this view is in.
    @Entry var closeSheet: () -> Void = {}
}

/// The open sheets, newest on top, each over its own dim; a tap on the dim closes the top one. A sheet comes up from
/// below the screen's edge as its dim fades in, and goes back down the same way (Stage: by Core Animation, from the
/// frame after it's built).
struct SheetLayer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    /// The sheets drawn: the model's, and the ones closed but still going down (`leaving`).
    @State private var shown: [Presented] = []
    @State private var leaving: [UUID] = []
    /// Each sheet's height, how far below it starts. Not observed: it's read as a sheet starts to move.
    @State private var heights = Heights()
    private final class Heights { var of: [UUID: CGFloat] = [:] }

    var body: some View {
        let moving = !still && !AB.stillSheets
        // The sheet being readied as its button is held comes last, hidden; presented, it's the same view (by id), so
        // it only comes up. Ones just presented are drawn at once, before `follow` adds them, so it never drops out.
        let waiting = model.sheets.filter { sheet in !shown.contains { $0.id == sheet.id } }
        let all = shown + waiting + [model.readySheet].compactMap { $0 }
        ZStack {
            ForEach(all) { sheet in
                // A closed sheet goes down as a live view that takes no taps: removed at once, it still took them as
                // it went, whatever was put on it or over it.
                let gone = leaving.contains(sheet.id)
                let ready = sheet.id == model.readySheet?.id
                Stage(shown: !ready, first: moving ? .up : .none, dim: true, leaving: gone && moving, height: { [heights] in heights.of[sheet.id] },
                      keep: { true }, once: true) {
                    ZStack(alignment: .bottom) {
                        // Above the sheet is its dim: a tap there closes it.
                        Color.clear.contentShape(Rectangle()).onTapGesture { close(sheet) }.accessibilityHidden(true)
                        SheetBox(tall: sheet.tall, close: { close(sheet) }, top: { if !gone && !ready { model.sheetTops[sheet.id] = $0 } }) { if AB.emptySheets { Color.clear.frame(height: Size.column / 2) } else { sheet.view } }
                            .environment(\.closeSheet, { close(sheet) })
                            // With what it runs on under (the home indicator, the keyboard): it comes up from below those.
                            .onGeometryChange(for: CGFloat.self) { $0.size.height + $0.safeAreaInsets.bottom } action: { [heights] in heights.of[sheet.id] = $0 }
                    }
                    .calm(model)
                }
                .ignoresSafeArea()
                .allowsHitTesting(!gone && !ready)
                .accessibilityHidden(gone || ready)
                .transition(.identity)
            }
        }
        .onChange(of: model.sheets.map(\.id), initial: true) { follow(moving) }
    }

    /// New sheets come up; closed ones go down, then leave.
    private func follow(_ moving: Bool) {
        let open = Set(model.sheets.map(\.id))
        let closed = shown.map(\.id).filter { !open.contains($0) && !leaving.contains($0) }
        for id in closed { model.sheetTops[id] = nil }
        shown += model.sheets.filter { sheet in !shown.contains { $0.id == sheet.id } }
        guard !closed.isEmpty else { return }
        guard moving else { shown.removeAll { closed.contains($0.id) }; return }
        leaving += closed
        Task {
            try? await Task.sleep(for: .seconds(Motion.settled))
            shown.removeAll { closed.contains($0.id) }
            leaving.removeAll { closed.contains($0) }
            for id in closed { heights.of[id] = nil }
        }
    }

    private func close(_ sheet: Presented) {
        // The keyboard goes in the same pass as the sheet, not first and then the sheet (measured: ~20-40 ms sooner).
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        model.dismiss(sheet.id)
    }
}

/// One sheet's box: the SHEET surface, on the screen's bottom edge (on the keyboard while it's up), as wide as the
/// screen up to the page column, as tall
/// as what it holds up to the screen (SheetFrame scrolls what's under its title past that). Its top (grab bar and
/// title row) follows a finger down and closes it when let go past 40% of its height or flicked.
private struct SheetBox<Content: View>: View {
    let tall: Bool
    let close: () -> Void
    /// Its top edge on the screen as it moves, for the pill to sit above.
    let top: (CGFloat) -> Void
    @ViewBuilder let content: Content
    @Environment(AppModel.self) private var model
    @State private var finger = Finger()
    @State private var pulling = false
    @State private var height: CGFloat = 0

    var body: some View {
        let _ = Sampler.note("sheet box body")
        VStack(spacing: 0) {
            Capsule().fill(Palette.handle).frame(width: Size.handle.width, height: Size.handle.height)
                .frame(maxWidth: .infinity).padding(.top, Size.handleTop).padding(.bottom, Space.s3)
                .contentShape(Rectangle())
                .gesture(drag)
                .accessibilityHidden(true)
            // As tall as what it holds up to the room there is: swapping a plain copy for a scrolling one
            // (ViewThatFits) when the keyboard came up rebuilt the content, so it jumped and its field lost the keyboard.
            Group { if tall { content } else { UpToContent { content } } }
            .environment(\.sheetDrag, drag)
        }
        .frame(maxWidth: Size.column, maxHeight: tall ? .infinity : nil, alignment: .top)
        .raised(.sheet, .sheet)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).minY }, action: top)
        .follow(finger, while: pulling)
        // While a pill shows, one as tall as the screen makes it room above its top edge (the PWA's --room).
        .padding(.top, Space.s2 + (model.toast == nil ? 0 : Size.row + Space.s2))
        .animation(Motion.still ? nil : Motion.eased(Motion.travel), value: model.toast == nil)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .onReceive(NotificationCenter.default.publisher(for: MotionCheck.pulled)) { note in
            if let y = note.object as? CGFloat { finger.y = y; pulling = true } else { letGo(finger.y, speed: 0, ahead: 0) }
        }
    }

    private var drag: AnyGesture<DragGesture.Value> {
        // Measured on the screen: in the sheet's own space the distance shrinks as the sheet follows the finger, so
        // a slow drag jittered.
        AnyGesture(DragGesture(minimumDistance: Space.s1, coordinateSpace: .global)
            .onChanged {
                finger.y = max(0, $0.translation.height)
                if !pulling { pulling = true }
            }
            .onEnded { letGo(max(0, $0.translation.height), speed: $0.velocity.height, ahead: $0.predictedEndTranslation.height - $0.translation.height) })
    }

    /// Closing, it stays where the finger left it and goes down from there; let go short, it slides back.
    private func letGo(_ down: CGFloat, speed: CGFloat, ahead: CGFloat) {
        finger.speed = speed
        if down > height * closeShare || ahead > height * closeShare { close() } else { pulling = false }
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

extension EnvironmentValues {
    /// A sheet's drag down, for its title row to carry too.
    @Entry var sheetDrag: AnyGesture<DragGesture.Value>?
}

/// A sheet's head and content (the PWA's Sheet): the title (and a line under it) beside its close, an X in a small
/// grey circle (the PWA's .control.close), then the content. Only the content scrolls: the title row stays put.
struct SheetFrame<Content: View>: View {
    @Environment(\.closeSheet) private var close
    @Environment(\.sheetDrag) private var drag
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
                .contentShape(Rectangle())
                .gesture(drag ?? AnyGesture(DragGesture().onChanged { _ in }))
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

/// The question (model.confirm) as a sheet over everything: what happens, the action (green, or red when it can't
/// be taken back) over Cancel.
struct AskLayer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let moving = !still && !AB.stillSheets
        ZStack(alignment: .bottom) {
            if let confirm = model.confirm {
                let cancel = { model.confirm = nil }
                let over = model.sheetClosing
                // Over a sheet's dim still fading out (Discard workout from its options), at full at once: the two
                // crossing let the screen behind brighten and darken again.
                Palette.scrim.ignoresSafeArea().onTapGesture(perform: cancel)
                    .transition(.asymmetric(insertion: .dim(moving && !over), removal: .dim(moving)))
                VStack(alignment: .leading, spacing: 0) {
                    Text(confirm.title).type(.t20).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
                    Text(confirm.message).type(.t14).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Space.s2)
                    VStack(spacing: Space.s3) {
                        // Only the question showing: one on its way out mustn't act again.
                        Button(confirm.label) { guard model.confirm?.id == confirm.id else { return }; model.confirm = nil; confirm.action() }
                            .buttonStyle(PrimaryStyle(discard: confirm.destructive))
                        Button("Cancel", action: cancel).buttonStyle(SecondaryStyle(height: Size.primary))
                    }
                    .padding(.top, Space.s4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .pad()
                .padding(.top, Space.s2)
                .frame(maxWidth: Size.column)
                .raised(.sheet, .sheet)
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { model.sheetTops[confirm.id] = $0 }
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape, cancel)
                .sensoryFeedback(confirm.destructive ? .warning : .impact(weight: .light), trigger: confirm.id)
                .transition(.sheet(moving))
            }
        }
        .motion(on: model.confirm?.id, moving)
        .onChange(of: model.confirm?.id) { old, _ in if let old { model.sheetTops[old] = nil } }
    }
}

/// The pill at the bottom (model.toast, the PWA's Toasts): a tick when something worked, Undo when there's something to
/// bring back, an alert when something went wrong. In a window of its own over the app's, which touches pass through
/// but for the pill, it sits `above` the floating bar under it (the nav pill, the rest timer, a docked button), on the
/// keyboard while it's up and just above the highest sheet's top edge. A newer one rises into the place as the older
/// goes up by its own height; pulled down past 40% of its height, or flicked, it goes.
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
            let view = going.host.view!, up = -(view.bounds.height + Space.s3)
            Moves.spring({ view.transform = .init(translationX: 0, y: toast == nil ? going.rise : up); view.alpha = 0 }) { _ in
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
        let bottom = place()
        let rise = replacing ? height + Space.s3 : model.sheetTops.isEmpty ? height + bottom : -Space.s4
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

    @discardableResult private func place() -> CGFloat {
        guard let window, let view = shown?.host.view else { return 0 }
        let screen = window.bounds.height, height = view.bounds.height
        let base = (keyboard > 0 ? keyboard + Space.s4 : floatingGap) + above
        let over = model?.sheetTops.values.min().map { screen - $0 + Space.s2 } ?? 0
        let bottom = min(max(base, over), screen - statusBarHeight - Space.s2 - height)
        view.center = CGPoint(x: window.bounds.midX, y: screen - bottom - height / 2)
        return bottom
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
        let down = max(0, pan.translation(in: view.superview).y)
        switch pan.state {
        case .changed: view.transform = .init(translationX: 0, y: down)
        case .ended, .cancelled:
            if down > view.bounds.height * closeShare || pan.velocity(in: view.superview).y > Self.flick { model?.endToast(shown.toast.id) }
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
                    .buttonStyle(SecondaryStyle(height: Size.tile, hug: true)).foregroundStyle(Palette.accent)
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
