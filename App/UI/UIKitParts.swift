import SwiftUI
import UIKit

// Theme's pieces for UIKit views (the workout's cards): the same tokens drawn by Core Animation, so a
// card that grows in a UIKit animation is resized by iOS's render server, with no SwiftUI update per change.

extension UIColor {
    static let text = UIColor(Palette.text), muted = UIColor(Palette.muted), accent = UIColor(Palette.accent)
    static let onGreen = UIColor(Palette.onGreen), danger = UIColor(Palette.danger), well = UIColor(Palette.well)
    static let greenWash = UIColor(Palette.greenWash), background = UIColor(Palette.background), placeholder = UIColor(Palette.placeholder)
}

extension TextStyle {
    private var uiStyle: UIFont.TextStyle {
        switch self { case .t12: .caption1; case .t14: .subheadline; case .t16: .headline; case .t20: .title3; case .t28: .title1; case .t32: .largeTitle; case .button: .callout }
    }
    private var uiWeight: UIFont.Weight {
        switch self { case .t12, .t16, .button: .semibold; case .t14: .regular; case .t20, .t28, .t32: .bold }
    }

    /// At the system text size, as Typeset's @ScaledMetric.
    func scaled(_ value: CGFloat, _ traits: UITraitCollection) -> CGFloat {
        UIFontMetrics(forTextStyle: uiStyle).scaledValue(for: value, compatibleWith: traits)
    }

    func font(_ traits: UITraitCollection, weight: UIFont.Weight? = nil, mono: Bool = false) -> UIFont {
        let points = scaled(self.size, traits), thickness = weight ?? uiWeight
        return mono ? .monospacedDigitSystemFont(ofSize: points, weight: thickness) : .systemFont(ofSize: points, weight: thickness)
    }
}

/// Text in a style (Typeset): the PWA's line height made up around the font's own, half above, half below and between
/// lines. One line unless `lines` is 0; `shrink` lets one line shrink to fit rather than cut.
final class Words: UILabel {
    private var style = TextStyle.t16
    private var weight: UIFont.Weight?
    private var mono = false

    convenience init(_ style: TextStyle, _ color: UIColor, weight: UIFont.Weight? = nil, mono: Bool = false, lines: Int = 0,
                     shrink: CGFloat? = nil, align: NSTextAlignment = .natural) {
        self.init(frame: .zero)
        (self.style, self.weight, self.mono) = (style, weight, mono)
        textColor = color
        numberOfLines = lines
        lineBreakStrategy = [] // lines break as CSS's do
        textAlignment = align
        if let shrink { adjustsFontSizeToFitWidth = true; minimumScaleFactor = shrink }
        restyle()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (words: Words, _) in words.restyle() }
    }

    private func restyle() {
        font = style.font(traitCollection, weight: weight, mono: mono)
        show(words, again: true)
    }

    /// The text shown (multi-line text keeps its line spacing).
    private(set) var words = ""
    /// Its height at a width, kept until its text or size changes (a card asks several times a move).
    private var measured: (width: CGFloat, height: CGFloat)?

    /// The same text again draws nothing (`again`: the font changed).
    func show(_ text: String, again: Bool = false) {
        guard again || text != words || self.text == nil else { return }
        words = text
        measured = nil
        guard numberOfLines != 1 else { self.text = text; return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = extra
        paragraph.alignment = textAlignment
        attributedText = NSAttributedString(string: text, attributes: [.font: font as Any, .foregroundColor: textColor as Any, .paragraphStyle: paragraph])
    }

    /// One line's height: the style's line, or the font's own when that's taller (as Typeset: the text, up to the
    /// screen's pixel as SwiftUI sizes it, and the extra round it).
    var line: CGFloat { lines(1) }
    private var extra: CGFloat { max(0, style.scaled(style.lineHeight, traitCollection) - font.lineHeight) }

    private func lines(_ count: Int) -> CGFloat {
        let n = CGFloat(count)
        return (n * font.lineHeight + (n - 1) * extra).pixelUp(scale) + extra
    }

    func height(for width: CGFloat) -> CGFloat {
        guard numberOfLines != 1 else { return line }
        if let measured, measured.width == width { return measured.height }
        let rect = (words as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin,
                                                    attributes: [.font: font as Any], context: nil)
        let height = lines(max(1, Int((rect.height / font.lineHeight).rounded())))
        measured = (width, height)
        return height
    }

    /// One line's width.
    var width: CGFloat { ceil((words as NSString).size(withAttributes: [.font: font as Any]).width) }
}

/// The screen's real rate, timed by a few of its frames at launch, back in front and when Low Power Mode changes:
/// iOS gives 120 as the screen's most even with Limit Frame Rate on.
@MainActor final class Refresh: NSObject {
    /// Frames a second. Set on the main thread only; read by Motion from anywhere.
    nonisolated(unsafe) private(set) static var rate = 0.0
    private static let shared = Refresh()
    private var link: CADisplayLink?
    private var ticks = 0
    /// The link that keeps the screen at its full rate, and until when (`hold`).
    private var holding: CADisplayLink?
    private var until: CFTimeInterval = 0

    /// A link on the main loop that asks for the screen's full rate: every one in the app, so none ticks out of step.
    nonisolated static func link(_ target: Any, _ selector: Selector) -> CADisplayLink {
        let link = CADisplayLink(target: target, selector: selector)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        return link
    }

    /// Keeps the screen at its full rate for `seconds`, a move's length: iOS picks each move's rate itself and may give a
    /// slow or small one (a fade, a page's short shift) less than 120 Hz. A link that asks holds it there, as the motion
    /// check's does, so what's measured is what's seen. Asked again meanwhile, it only lasts longer.
    static func hold(_ seconds: Double) {
        shared.until = max(shared.until, CACurrentMediaTime() + seconds)
        if shared.holding == nil { shared.holding = link(shared, #selector(held)) }
    }

    @objc private func held(_ link: CADisplayLink) {
        guard link.timestamp >= until else { return }
        link.invalidate()
        holding = nil
    }

    static func start() {
        rate = Double(UIScreen.main.maximumFramesPerSecond)
        for name in [UIApplication.didBecomeActiveNotification, Notification.Name.NSProcessInfoPowerStateDidChange] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { shared.time() } }
        }
        shared.time()
    }

    private func time() {
        guard link == nil else { return }
        ticks = 0
        link = Self.link(self, #selector(tick))
    }

    /// The third frame's length: the first ones come as the screen picks up speed.
    @objc private func tick(_ link: CADisplayLink) {
        ticks += 1
        guard ticks >= 3 else { return }
        Self.rate = (1 / (link.targetTimestamp - link.timestamp)).rounded()
        Sampler.note("refresh \(Int(Self.rate)) Hz")
        link.invalidate()
        self.link = nil
    }
}

/// Runs once on the screen's next frame: after the update in progress has been committed.
@MainActor final class NextFrame: NSObject {
    private let action: () -> Void
    private var link: CADisplayLink?

    private init(_ action: @escaping () -> Void) { self.action = action }

    static func run(_ action: @escaping () -> Void) {
        let next = NextFrame(action)
        // The link holds its target until it's invalidated, on its one tick.
        next.link = Refresh.link(next, #selector(tick))
    }

    @objc private func tick() {
        link?.invalidate()
        link = nil
        action()
    }
}

extension UIView {
    /// The screen's pixels a point (a view not yet on screen has none of its own).
    var scale: CGFloat { max(traitCollection.displayScale, UITraitCollection.current.displayScale, 1) }

    /// A point in this view's space moved to where the view is shown now (mid-move its frame is where it's going).
    func onScreen(_ point: CGPoint) -> CGPoint {
        guard let shown = layer.presentation(), let root = window?.layer else { return point }
        return shown.convert(layer.convert(point, to: root), from: nil)
    }
}

extension CGFloat {
    /// Up to the next whole pixel, as SwiftUI sizes text and views (a hair under one counts as on it).
    func pixelUp(_ scale: CGFloat) -> CGFloat { ((self * scale) - 0.001).rounded(.up) / scale }
}

/// A gradient-backed view: its gradient resizes with it in a UIKit animation.
class Shade: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }
    var gradient: CAGradientLayer { layer as! CAGradientLayer }
}

/// RAISED (Raised): the shade, no shadow. It follows its frame, so it grows with a card in a UIKit animation.
/// `radius` nil: a pill.
final class RaisedView: Shade {
    private let radius: CGFloat?
    var surface: Surface { didSet { if surface != oldValue { paint() } } }

    init(_ surface: Surface, radius: CGFloat?) {
        (self.surface, self.radius) = (surface, radius)
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.cornerCurve = radius == nil ? .circular : .continuous
        paint()
    }

    required init?(coder: NSCoder) { nil }

    private func paint() {
        UIView.performWithoutAnimation { gradient.colors = surface.shade.map { UIColor($0).cgColor } }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = radius ?? bounds.height / 2
    }
}

/// SUNK (Sunk): the dark well with a soft inner shadow at its top; a ring (green focused, red wrong) when given.
final class SunkView: UIView {
    private let caster = CALayer()
    var ring: UIColor? { didSet { if ring != oldValue { edge() } } }

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.backgroundColor = UIColor.well.cgColor
        layer.cornerRadius = Radius.inner
        layer.cornerCurve = .continuous
        layer.masksToBounds = true // the inner shadow stays in the well
        caster.shadowColor = UIColor.black.cgColor
        caster.shadowOpacity = Float(Depth.well)
        caster.shadowRadius = Depth.wellRadius
        caster.shadowOffset = CGSize(width: 0, height: Depth.wellY)
        layer.addSublayer(caster)
        edge()
    }

    required init?(coder: NSCoder) { nil }

    private func edge() {
        layer.borderWidth = ring == nil ? Size.hairline : Depth.ring
        layer.borderColor = (ring ?? UIColor.white.withAlphaComponent(Depth.rim)).cgColor
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        caster.frame = bounds
        // A frame round the well: its shadow falls inside.
        let frame = UIBezierPath(rect: bounds.insetBy(dx: -Space.s4, dy: -Space.s4))
        frame.append(UIBezierPath(roundedRect: bounds, cornerRadius: Radius.inner).reversing())
        caster.shadowPath = frame.cgPath
    }
}

/// A button that dims while pressed (CardStyle) and fades when disabled. `onPress` dims something else instead (a
/// whole card whose edge is outside the button).
class PressControl: UIControl {
    var action: () -> Void = {}
    var onPress: ((Bool) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityTraits = .button
        addTarget(self, action: #selector(fire), for: .touchUpInside)
        addTarget(self, action: #selector(lifted), for: .touchUpOutside)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func fire() { action() }

    /// Where the touch went down, on the screen (a tap's drift is measured there, not on a control that moves).
    private var downAt: CGPoint?
    /// How far a finger may drift and still tap.
    private static let drift = Size.control / 2

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        downAt = touch.location(in: nil)
        return super.beginTracking(touch, with: event)
    }

    /// Lifted outside its frame but inside where it's shown, without the finger drifting: it moved under a still
    /// finger mid-move. (Cancelled touches, a scroll taking over, don't come here.)
    @objc private func lifted(_ control: UIControl, _ event: UIEvent) {
        guard let touch = event.allTouches?.first, let downAt else { return }
        let at = touch.location(in: nil)
        guard hypot(at.x - downAt.x, at.y - downAt.y) <= Self.drift, bounds.contains(onScreen(touch.location(in: self))) else { return }
        action()
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            if let onPress { onPress(isHighlighted) } else { press(isHighlighted) }
        }
    }

    override var isEnabled: Bool { didSet { alpha = isEnabled ? 1 : Press.faded } }

    /// Pressed, it dips and springs back (Pressed, Theme): drawn that small only, its own size and place untouched, so
    /// a layout meanwhile sets its frame as ever.
    private func press(_ on: Bool) {
        let key = "transform.scale"
        let move = CABasicAnimation(keyPath: key)
        move.fromValue = layer.presentation()?.value(forKeyPath: key) ?? 1
        move.toValue = on ? Press.scale : 1
        // With Reduce Motion it's that small at once (no length at all would be Core Animation's own quarter second).
        move.duration = Motion.still ? .leastNonzeroMagnitude : Motion.fast
        move.timingFunction = CAMediaTimingFunction(controlPoints: Float(Motion.curve.start.x), Float(Motion.curve.start.y), Float(Motion.curve.end.x), Float(Motion.curve.end.y))
        move.fillMode = .forwards
        move.isRemovedOnCompletion = !on
        layer.add(move, forKey: "press")
    }
}

/// A round button holding one icon (RoundButton); no surface: flat, as a card's own (the PWA's .card .control).
final class RoundControl: PressControl {
    /// The symbol, turned on its own (the workout's jump key points up or down).
    let icon = UIImageView()

    init(_ icon: Icon, tint: UIColor = .text, surface: Surface? = .control) {
        super.init(frame: CGRect(x: 0, y: 0, width: Size.control, height: Size.control))
        if let surface {
            let fill = RaisedView(surface, radius: nil)
            fill.frame = bounds
            fill.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(fill)
        }
        self.icon.image = icon.ui(IconSize.round)
        self.icon.tintColor = tint
        self.icon.contentMode = .center
        self.icon.frame = bounds
        self.icon.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(self.icon)
    }

    required init?(coder: NSCoder) { nil }
}

extension Icon {
    /// The symbol at the PWA's size, as Icon.image draws it.
    func ui(_ size: CGFloat = IconSize.regular, bold: Bool = false) -> UIImage? {
        UIImage(systemName: rawValue, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: bold ? .bold : .semibold))
    }
}

/// The PWA's swipe to arm (SwipeToArm) on a UIKit view: a swipe (or flick) left or a long press arms it, a swipe
/// right disarms it.
final class Arming: NSObject, UIGestureRecognizerDelegate {
    var armed = false
    /// Readied as the finger lands, so its buzz isn't late (Neon C).
    private let buzz = UIImpactFeedbackGenerator(style: .heavy)
    private let changed: (Bool) -> Void

    init(_ view: UIView, changed: @escaping (Bool) -> Void) {
        self.changed = changed
        super.init()
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned))
        pan.delegate = self
        view.addGestureRecognizer(pan)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
        hold.minimumPressDuration = SwipeToArm.hold
        hold.delegate = self
        view.addGestureRecognizer(hold)
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        buzz.prepare()
        return true
    }

    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
        let velocity = pan.velocity(in: pan.view)
        return abs(velocity.x) > abs(velocity.y) && (armed || velocity.x < 0)
    }

    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        guard pan.state == .ended || pan.state == .cancelled else { return }
        letGo(pan.translation(in: pan.view).x, pan.velocity(in: pan.view).x)
    }

    /// Let go this far sideways at this speed (the motion test calls it too).
    func letGo(_ x: CGFloat, _ velocity: CGFloat) { set(abs(velocity) > SidewaysPan.flick ? velocity < 0 : x < 0) }

    @objc private func held(_ hold: UILongPressGestureRecognizer) { if hold.state == .began { set(true) } }

    private func set(_ now: Bool) {
        guard now != armed else { return }
        armed = now
        if now { buzz.impactOccurred() }
        changed(now)
    }
}

enum Moves {
    /// A part's change as SwipeToArm's motion: cross-faded on the app's curve (at once with Reduce Motion).
    @MainActor static func swap(_ change: @escaping () -> Void) {
        if Motion.still { change() } else { spring(change) }
    }

    /// The app's move (Motion.move) in UIKit. What's moving still takes touches and a new move starts from where it is,
    /// as in SwiftUI (UIKit's default ignored them until it settled, so a quick next tap was lost).
    @MainActor static func spring(_ change: @escaping () -> Void, completion: ((Bool) -> Void)? = nil) {
        spring(Motion.normal, change, completion: completion)
    }

    /// A screen fading in or out (a tab, a page, the workout, a sheet): Motion.travel.
    @MainActor static func travel(_ change: @escaping () -> Void) { spring(Motion.travel, change) }

    /// Something going `distance` points (a card, the page), at the app's pace (Motion.length): how long it takes.
    @discardableResult @MainActor static func travel(over distance: CGFloat, _ change: @escaping () -> Void) -> Double {
        let length = Motion.length(distance)
        spring(length, change)
        return length
    }

    @MainActor static func spring(_ length: Double, _ change: @escaping () -> Void, completion: ((Bool) -> Void)? = nil) {
        // Reduce Motion, here for every move: the screen cross-fades to where it ends (Neon D).
        if Motion.still, let window = keyWindow {
            return UIView.transition(with: window, duration: Motion.fast, options: [.transitionCrossDissolve, .allowUserInteraction],
                                     animations: { UIView.performWithoutAnimation(change) }, completion: completion)
        }
        Refresh.hold(length)
        let move = UIViewPropertyAnimator(duration: length, timingParameters: UICubicTimingParameters(controlPoint1: Motion.curve.start, controlPoint2: Motion.curve.end))
        move.addAnimations(change)
        if let completion { move.addCompletion { completion($0 == .end) } }
        move.startAnimation()
    }

    /// The shake (Motion.shake): sideways and back, added to wherever it sits.
    @MainActor static func shake(_ layer: CALayer) {
        guard !Motion.still else { return }
        let move = CAKeyframeAnimation(keyPath: "position.x")
        move.values = Motion.shake
        move.isAdditive = true
        move.duration = Motion.shakeLength
        layer.add(move, forKey: "shake")
    }

    /// The pop (Pop): swells from Pop.from past full size and settles, fading in over its first part.
    @MainActor static func pop(_ layer: CALayer) {
        guard !Motion.still else { return }
        let steps = 30
        let done = (0...steps).map { Motion.ease.value(at: Double($0) / Double(steps)) }
        let scale = CAKeyframeAnimation(keyPath: "transform.scale")
        scale.values = done.map(Pop.scale)
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = done.map { min(1, $0 / Pop.peak) }
        let group = CAAnimationGroup()
        group.animations = [scale, fade]
        group.duration = Motion.normal
        layer.add(group, forKey: "pop")
    }
}

/// A number that rolls its digits to a new value instead of jumping (the PWA's Roll): each digit a column of 0-9
/// behind a one-line window, and only the column moves. Digits are keyed from the right, so 9 to 10 rolls the last
/// one and the new one appears. With `from`, it starts there and rolls up once it's on screen (the XP on Complete).
struct Roll: UIViewRepresentable {
    let value: Int
    var from: Int?
    let style: TextStyle
    var color = Palette.muted

    func makeUIView(context: Context) -> RollView { RollView(style: style, color: UIColor(color), shown: String(from ?? value), then: from == nil ? nil : String(value)) }
    func updateUIView(_ view: RollView, context: Context) { view.show(String(value)) }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: RollView, context: Context) -> CGSize? { uiView.intrinsicContentSize }
}

final class RollView: UIView {
    private let font: UIFont
    private let line: CGFloat
    private let color: UIColor
    /// Each place from the right: its window and, for a digit, the column in it.
    private var places: [(window: UIView, column: UILabel, digit: Bool)] = []
    private var shown: String
    private var then: String?

    init(style: TextStyle, color: UIColor, shown: String, then: String?) {
        let metrics = UIFontMetrics.default
        font = metrics.scaledFont(for: .monospacedDigitSystemFont(ofSize: style.size, weight: style.weight == .regular ? .regular : style.weight == .semibold ? .semibold : .bold))
        line = metrics.scaledValue(for: style.lineHeight)
        self.color = color
        self.shown = shown
        self.then = then
        super.init(frame: .zero)
        isAccessibilityElement = true
        lay(shown, moving: false)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { CGSize(width: places.reduce(0) { $0 + $1.window.bounds.width }, height: line) }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, let then else { return }
        self.then = nil
        show(then)
    }

    func show(_ value: String) {
        guard then == nil, value != shown else { return }
        shown = value
        lay(value, moving: !Motion.still)
    }

    private func lay(_ value: String, moving: Bool) {
        accessibilityLabel = value
        let chars = Array(value.reversed())
        // Kept from the right while a place stays a digit (or the same mark); a new place shows at its digit at once.
        var fresh = Set<Int>()
        for (index, char) in chars.enumerated() where index >= places.count || places[index].digit != char.isNumber || (!char.isNumber && places[index].column.text != String(char)) {
            if index < places.count { places[index].window.removeFromSuperview() }
            let window = UIView(), column = UILabel()
            window.clipsToBounds = true
            column.font = font
            column.textColor = color
            column.numberOfLines = 0
            let style = NSMutableParagraphStyle()
            style.minimumLineHeight = line; style.maximumLineHeight = line
            column.attributedText = NSAttributedString(string: char.isNumber ? "0123456789".map(String.init).joined(separator: "\n") : String(char), attributes: [.paragraphStyle: style])
            column.sizeToFit()
            window.frame.size = CGSize(width: column.bounds.width, height: line)
            window.addSubview(column)
            addSubview(window)
            if index < places.count { places[index] = (window, column, char.isNumber) } else { places.append((window, column, char.isNumber)) }
            fresh.insert(index)
        }
        while places.count > chars.count { places.removeLast().window.removeFromSuperview() }
        var x: CGFloat = 0
        for place in places.reversed() { place.window.frame.origin.x = x; x += place.window.bounds.width }
        invalidateIntrinsicContentSize()
        let place = { (all: Bool) in
            for (index, char) in chars.enumerated() where self.places[index].digit && all == fresh.contains(index) {
                self.places[index].column.frame.origin.y = -CGFloat(char.wholeNumberValue ?? 0) * self.line
            }
        }
        place(true)
        guard moving else { return place(false) }
        Moves.spring { place(false) }
    }
}

