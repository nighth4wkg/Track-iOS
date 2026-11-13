import SwiftUI
import TrackCore

extension View {
    /// The workout's set numbers typed on one keyboard: an unseen input (KeyInput) stays first responder while any
    /// set is typed in, so Next only moves the highlight. A field taking the keyboard made iOS rebuild it, most of
    /// what each Next cost. The set being typed in is scrolled into view, as iOS does for a field it focuses.
    func setKeyboard(_ focus: Binding<String?>) -> some View { modifier(SetKeyboard(focus: focus)) }
}

private struct SetKeyboard: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var focus: String?

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content
                .background(alignment: .topLeading) {
                    // Only built while typing, so there's no field of its own for VoiceOver or the UI tests (the set's
                    // boxes are) and nothing for iOS to hand the keyboard back to when a sheet closes. The keyboard going
                    // by itself (dragged away, another field taking it) ends the typing.
                    if focus != nil {
                        KeyInput { if focus != nil { focus = nil } }
                            .frame(width: Size.anchor, height: Size.anchor).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .onChange(of: focus) { reveal(proxy) }
                // A question over the workout ends the typing, rather than leaving the keyboard under it.
                .onChange(of: model.confirm != nil) { _, open in if open { focus = nil } }
                // The keyboard coming up (or the bar over it changing) can cover the set.
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { _ in reveal(proxy) }
        }
    }

    /// Scrolls just enough to show the set being typed in, once a card it opens has its height.
    private func reveal(_ proxy: ScrollViewProxy) {
        guard let focus, let dot = focus.lastIndex(of: ".") else { return }
        let set = String(focus[..<dot])
        DispatchQueue.main.async { CardList.reveal(set, top: false) }
    }
}

/// The unseen input: the system's decimal pad, whose keys go to the set row being typed in (SetRowView.key).
struct KeyInput: UIViewRepresentable {
    /// A key: the text added, or nil for delete.
    static let typed = Notification.Name("KeyInput.typed")
    let onEnd: () -> Void

    func makeUIView(context: Context) -> Field { Field() }

    func updateUIView(_ view: Field, context: Context) {
        view.onEnd = onEnd
        guard !view.started else { return }
        view.started = true
        // After the update: taking the keyboard changes the safe area being laid out.
        DispatchQueue.main.async { _ = view.becomeFirstResponder() }
    }

    /// Typing ended: the keyboard goes with the field.
    static func dismantleUIView(_ view: Field, coordinator: ()) {
        view.onEnd = {}
        _ = view.resignFirstResponder()
    }

    final class Field: UIView, UIKeyInput {
        var onEnd: () -> Void = {}
        var started = false
        var keyboardType: UIKeyboardType = .decimalPad
        override var canBecomeFirstResponder: Bool { true }
        var hasText: Bool { true }
        func insertText(_ text: String) { NotificationCenter.default.post(name: KeyInput.typed, object: text) }
        func deleteBackward() { NotificationCenter.default.post(name: KeyInput.typed, object: nil) }
        override func resignFirstResponder() -> Bool {
            let resigned = super.resignFirstResponder()
            if resigned { onEnd() }
            return resigned
        }
    }
}

extension TrainingSet {
    /// What's wrong with a set's typed numbers, worded as on the website: every field out of range (each gets a red
    /// edge) and the first one's message (shown under the row).
    static func inputError(weight: String, reps: String, rir: String, unit: TrackCore.Settings.Unit) -> (fields: Set<String>, message: String)? {
        var bad: [(field: String, message: String)] = []
        if !weight.isEmpty, kilograms(from: weight, unit: unit).map({ $0 <= Limits.kg }) != true {
            bad.append(("kg", "Enter a weight from \(Limits.wholeRange(0...Limits.kg, unit))."))
        }
        if !reps.isEmpty, wholeNumber(reps).map({ (1...Limits.reps).contains($0) }) != true {
            bad.append(("reps", "Reps must be a whole number from 1 to \(Limits.grouped(Limits.reps))."))
        }
        if !rir.isEmpty, wholeNumber(rir).map({ (0...Limits.rir).contains($0) }) != true {
            bad.append(("rir", "RIR must be a whole number from 0 to \(Limits.rir)."))
        }
        return bad.first.map { (Set(bad.map(\.field)), $0.message) }
    }
}
