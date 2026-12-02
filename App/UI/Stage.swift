import SwiftUI
import UIKit

/// A tab in its own hosting controller. Hidden (`shown` false), it's kept built and in the window, only hidden, and
/// isn't given new versions, so a change elsewhere (a set typed, a toast) skips it.
struct Stage<Content: View>: UIViewControllerRepresentable {
    var shown = true
    @ViewBuilder let content: Content

    func makeUIViewController(context: Context) -> Holder {
        let holder = Holder(UIHostingController(rootView: content))
        holder.show(shown)
        // Built once in the window as soon as it's there and sized (a tab as the app starts, a page readied as
        // its button is held), so the first time it's shown isn't the build.
        if !shown { holder.prebuildWhenPlaced() }
        return holder
    }

    func updateUIViewController(_ holder: Holder, context: Context) {
        // Hidden, it isn't given each new version: it gets the latest when it's shown again.
        guard shown || holder.shown else { return }
        let start = CACurrentMediaTime(), was = holder.shown, ready = holder.built
        holder.host.rootView = content
        let given = CACurrentMediaTime()
        holder.show(shown)
        if shown != was {
            let ahead = shown && !ready ? ", not built ahead" : ""
            Sampler.note("stage \(shown ? "shown" : "hidden"): content \(Int((given - start) * 1000)) ms, show \(Int((CACurrentMediaTime() - given) * 1000)) ms\(ahead)")
        }
    }

    final class Holder: UIViewController {
        let host: UIHostingController<Content>
        private(set) var shown = false
        /// Put in the window and laid out at least once (shown, or built hidden ahead of it).
        private(set) var built = false

        init(_ host: UIHostingController<Content>) {
            self.host = host
            super.init(nibName: nil, bundle: nil)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            host.view.backgroundColor = .clear
            addChild(host)
            host.didMove(toParent: self)
        }

        override func loadView() { view = StageView() }

        /// Waits for SwiftUI to put it in the window and size it: tried on the next turn instead, most readied sheets
        /// and the Lift page weren't there yet and were built as they showed (build 131: 10 of 11 sheets).
        func prebuildWhenPlaced() {
            loadViewIfNeeded()
            (view as? StageView)?.placed = { [weak self] in self?.prebuild() }
        }

        private func prebuild() {
            guard !shown, host.view.superview == nil, view.window != nil else { return }
            show(true)
            host.view.layoutIfNeeded()
            show(false)
        }

        func show(_ on: Bool) {
            loadViewIfNeeded()
            if on, host.view.superview == nil {
                host.view.frame = view.bounds
                host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                view.addSubview(host.view)
            } else if !on, host.view.superview != nil {
                // Hidden, it stays in the window, only hidden: taken out and put back, a tab's first frame was 15-42 ms
                // of SwiftUI re-attaching the whole page (build 121-122), though nothing in it had changed.
                // Hidden, a field in it would keep the keyboard up over what shows instead.
                host.view.endEditing(true)
                // Its safe area is left as it is: switched off while hidden and on as it showed, the whole screen was
                // laid out again in the tap's frame (128: a readied Split page 0 ms -> 45, every move and tab too).
                host.view.isHidden = true
            }
            if on { host.view.isHidden = false; built = true }
            // An empty holder over the shown screen mustn't take its touches.
            view.isUserInteractionEnabled = on
            shown = on
        }
    }
}

/// A Stage's own view: tells once when it's in the window and sized, on the turn after (its subviews aren't changed
/// in the middle of a layout).
private final class StageView: UIView {
    var placed: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        guard window != nil, !bounds.isEmpty, let placed else { return }
        self.placed = nil
        DispatchQueue.main.async(execute: placed)
    }
}

/// The app's way inside a screen of its own, as Shell's: words and numbers change in place, and a change shows at once
/// unless it says how it moves. It reads what its screen draws from, so each change passes through it on the way
/// down, as it did through Shell; without that, a change drawn only below it (the rest's ±15s) took a part's own animation (the
/// rest timer rose in again: build 102).
struct Calm<Content: View>: View {
    /// Given, not from the environment: this is the top of its screen, where the environment starts empty.
    let model: AppModel
    /// A page's screen: hidden (under another, the workout kept for later) it reads nothing but which screen is on
    /// top, so no change elsewhere (a sheet, a toast, a set) redraws it. The hidden workout redrew in other screens'
    /// first frames (build 122).
    var screen: Pages.Screen?
    @ViewBuilder let content: Content

    var body: some View {
        let live = screen.map { Pages.want(model).last == $0 } ?? true
        Sampler.note("calm \(live ? "live" : "hidden")")
        // Only what's drawn below it (the training, the question SetKeyboard closes the keyboard for, the workout's bench):
        // reading the sheets and toast too, a page re-ran under each of them (129).
        if live {
            _ = (model.training, model.confirm?.id, model.bench)
        }
        // A new day draws it anew: dates and "today" are worked out as it draws.
        return content
            .environment(\.shown, live)
            .id(model.day)
            .environment(model)
            .tint(Palette.accent)
            .contentTransition(.identity)
            .transaction { $0.disablesAnimations = true }
    }
}

extension View {
    /// This as a screen of its own (Calm).
    func calm(_ model: AppModel) -> some View { Calm(model: model) { self } }
}
