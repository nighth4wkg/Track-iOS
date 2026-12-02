import SwiftUI
import UIKit

/// A tab in its own hosting controller, moved by Core Animation once it's built: put up out of sight at its starting
/// place this frame, sent on its way the next, so the move runs in the render server (SwiftUI's own moves started with
/// the screen's build: 20-80 ms late, build 101). Hidden (`shown` false), it's kept built and in the window, only
/// hidden, and isn't given new versions, so a change elsewhere (a set typed, a toast) skips it.
struct Stage<Content: View>: UIViewControllerRepresentable {
    enum Way { case none, left }
    var shown = true
    /// How it comes in when shown again: from the left (a tab chosen, a page come back to).
    var again: Way = .none
    @ViewBuilder let content: Content

    func makeUIViewController(context: Context) -> Holder {
        let holder = Holder(UIHostingController(rootView: content))
        holder.show(shown, coming: .none)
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
        holder.show(shown, coming: again)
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
        /// Each move's number: a move waiting for its next frame doesn't start if another has come since.
        private var moves = 0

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
            show(true, coming: .none)
            host.view.layoutIfNeeded()
            show(false, coming: .none)
        }

        func show(_ on: Bool, coming way: Way) {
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
            if on, !shown { arrive(way) }
            // An empty holder over the shown screen mustn't take its touches.
            view.isUserInteractionEnabled = on
            shown = on
        }

        /// Out of sight where it starts this frame (the frame it's built in), on its way from the next.
        private func arrive(_ way: Way) {
            moves += 1
            let move = moves, moving = host.view!
            guard way != .none, !Motion.still else {
                UIView.performWithoutAnimation { moving.transform = .identity; moving.alpha = 1 }
                return
            }
            UIView.performWithoutAnimation {
                switch way {
                case .left: moving.transform = CGAffineTransform(translationX: -Space.s6, y: 0); moving.alpha = 0
                case .none: break
                }
            }
            NextFrame.run { [weak self] in
                guard let self, moves == move, shown else { return }
                Moves.travel { moving.transform = .identity; moving.alpha = 1 }
            }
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
    /// Hidden (a page under another, the workout kept for later) it reads nothing, so no change elsewhere (a sheet,
    /// a toast, a set) redraws it: shown again, it's given the latest (Stage). The hidden workout redrew in other
    /// screens' first frames (build 122).
    var live = true
    @ViewBuilder let content: Content

    var body: some View {
        Sampler.note("calm \(live ? "live" : "hidden")")
        // Only what's drawn below it (the training, the question SetKeyboard closes the keyboard for, the workout's bench):
        // reading the pages, sheets and toast too, a page re-ran as it was left (Split back: its body 19 ms after the
        // tab showed, 129) and under each sheet or toast.
        if live {
            _ = (model.training, model.confirm?.id, model.bench)
        }
        // A new day draws it anew: dates and "today" are worked out as it draws.
        return content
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
