import SwiftUI
import TrackCore
import UIKit

// Track's look, token for token the PWA's (Track-pwa pwa/src/styles.css :root): dark only, solid surfaces lit from
// above, built from two recipes. RAISED (cards, sheets, controls, tiles, buttons, the nav pill): a top-to-bottom shade,
// a faint light line along the top edge and a small soft shadow. SUNK (fields, segment tracks, bars): a darker well
// with a soft inner shadow at the top (Depth). How it moves is Motion, below.
enum Palette {
    static let background = Color(hex: Hex.night)
    static let text = Color(hex: 0xF7F8F6)
    static let muted = Color(hex: 0xA9B0B6)
    static let placeholder = Color(hex: 0x7D858C)
    static let faint = Color(hex: 0x5A6066)
    static let accent = Color(hex: Hex.mint)
    /// Behind a green label (a badge), and a picked day.
    static let greenWash = Color(hex: Hex.mint, opacity: 0.12)
    static let greenPick = Color(hex: Hex.mint, opacity: 0.15)
    /// Words on the green button.
    static let onGreen = Color(hex: 0x0B2A18)
    static let danger = Color(hex: 0xFF6B6B)
    /// The SUNK well.
    static let well = Color(hex: 0x0E1013)
    static let handle = Color(hex: 0x6E757C)
    /// Last period's bars on the Progress chart.
    static let previous = Color(hex: 0x30343B)
    static let line = Color.white.opacity(0.12)
    static let wash = Color.white.opacity(0.06)
    static let scrim = Color.black.opacity(0.65)
    /// Starter, Novice, Solid, Strong, Elite (the PWA's --rank-0 to --rank-4).
    static let ranks: [Color] = [Color(hex: 0xA9B0B6), Color(hex: 0x5AA7EC), Color(hex: 0x4CC38A), Color(hex: 0xE8A93A), Color(hex: 0xB287F5)]
}

/// The RAISED fills, top to bottom.
enum Surface {
    case card, sheet, nav, float, control, green

    var shade: [Color] {
        switch self {
        case .card: [Color(hex: 0x22252B), Color(hex: 0x1C1F24)]
        case .sheet: [Color(hex: 0x25292F), Color(hex: 0x1E2126)]
        case .nav: [Color(hex: 0x24272D), Color(hex: 0x1D2025)]
        case .float: [Color(hex: 0x292D33), Color(hex: 0x22252B)]
        case .control: [Color(hex: 0x30343B), Color(hex: 0x272B31)]
        case .green: [Color(hex: 0x5AEE9A), Color(hex: 0x44DC87)]
        }
    }
    /// The light line along the top edge: brighter on green.
    var edge: Double { self == .green ? 0.4 : 0.08 }
}

enum Size {
    /// Every tap target: round buttons, fields, done keys, set rows.
    static let control: CGFloat = 44
    /// The main action.
    static let primary: CGFloat = 48
    /// Numbered tiles, calendar days.
    static let tile: CGFloat = 40
    /// One set-table column.
    static let cell: CGFloat = 48
    /// A list row.
    static let row: CGFloat = 56
    /// The floating nav pill and rest timer.
    static let nav: CGFloat = 60
    static let navWidth: CGFloat = 344
    /// A small segment button, and a segment button.
    static let compact: CGFloat = 32
    static let segment: CGFloat = 36
    static let emblem: CGFloat = 56
    /// A progress bar, a chart bar, a trained day's dot, the sheet's handle.
    static let bar: CGFloat = 8
    static let chartBar: CGFloat = 10
    static let dot: CGFloat = 5
    static let handle = CGSize(width: 40, height: 5)
    /// Room above a sheet's handle (the PWA's .overlay top padding).
    static let handleTop: CGFloat = 10
    static let chart: CGFloat = 96
    /// The narrowest a side-by-side tile gets.
    static let tileMin: CGFloat = 160
    /// The page column and the sign-in column.
    static let column: CGFloat = 600
    static let narrow: CGFloat = 480
    /// A view that is there only to hold the keyboard: the smallest that can.
    static let anchor: CGFloat = 1
    /// The line between rows and under the chart's guides.
    static let hairline: CGFloat = 1
    /// A card row holding a control, padded all round (Home's splits, rows being arranged).
    static let controlRow: CGFloat = control + Space.s4 * 2
}

/// Insets of single parts (the PWA's --pad-*).
enum Pad {
    /// A main button's sides, a secondary button's, a field's, a pill's message side, a badge's top and bottom.
    static let primary: CGFloat = 20, secondary: CGFloat = 18, field: CGFloat = 14, toast: CGFloat = 20, badge: CGFloat = 3
}

/// Gaps of single parts (the PWA's --gap-*): a tab's icon to its word, a chart key's swatch to its word.
enum Gap {
    static let tab: CGFloat = 2, key: CGFloat = 6
    /// SwiftUI's Label: its icon to its title (measured on the iPhone, for the UIKit card's Add set).
    static let label: CGFloat = 10
}

/// How far a one-line figure may shrink to fit a narrow screen rather than wrap: a tile's figure or a set's
/// "Last", a set's typed value, a rank's name.
enum Shrink {
    static let figure: CGFloat = 0.7, value: CGFloat = 0.5, label: CGFloat = 0.8
}

/// Rings: across, and stroke (the PWA's RINGS).
enum Rings {
    static let level = (size: CGFloat(96), stroke: CGFloat(8))
    static let week = (size: CGFloat(88), stroke: CGFloat(8))
    static let rest = (size: CGFloat(36), stroke: CGFloat(4))
}

enum IconSize {
    static let small: CGFloat = 16, medium: CGFloat = 18, regular: CGFloat = 20, logo: CGFloat = 22, emblem: CGFloat = 26, mark: CGFloat = 28
    /// A round button's icon.
    static let round: CGFloat = 19
}

/// How the app moves: what comes or goes takes iOS's own curve (`move`); what finishes a finger's move settles at
/// `fast`. Only transform and opacity animate, so a moving part never lays anything out again; with Reduce Motion
/// nothing moves (the PWA's prefers-reduced-motion).
enum Motion {
    /// --motion-fast (s): a dragged thing let go short of its goal slides back this long.
    static var fast: Double { 0.16 * pace / speed }
    /// A sheet, a pill or a screen's content coming or going: the PWA's --motion. At 0.3 s the spring's gentle start read
    /// as a lag after the tap at 60 Hz (build 102: a card took ~0.4 s to settle, the PWA's 0.24).
    static var normal: Double { 0.24 * pace / speed }
    /// A screen or sheet coming or going (a tab, a page, the workout, a sheet), one length whatever it covers: what moves
    /// a distance takes `length`. At 60 Hz 0.24 s read as a stutter though no frame was lost (each frame a big step):
    /// the owner chose 0.48 by eye (build 106). The PWA's --motion-travel.
    static var travel: Double { (AB.number("-ab-travel60") ?? travelAt60) * pace / speed }
    static let travelAt60 = 0.48
    /// A move and the frames just after it are over: what's taken down after one waits this long (a page gone back
    /// from, a closed sheet, the workout). At `travel` it came down in a move's last frames (build 131: 27-34 ms).
    static var settled: Double { travel * 1.5 }
    /// The app's pace: the most anything moving a distance (a card, the page's scroll) goes in one frame at its
    /// fastest, in points. A move as long whatever its distance stepped further a frame the further it went, so a
    /// card opening on many sets read as a stutter at 60 Hz while a set added didn't (build 109). The owner's pick by
    /// eye on build 110 (its Finer steps, three quarters of 17); -ab-step to judge another. Sheets keep `travel`: at
    /// this pace their height read as too slow (build 110).
    static let step = AB.number("-ab-step") ?? paceStep
    static let paceStep = 12.75
    /// The rate the pace was picked at: a slower screen takes longer rather than stepping further.
    static let paceRate = 60.0
    /// On a screen faster than `paceRate` (90, 120 Hz) every move is this much faster than at 60 Hz, in smaller steps
    /// (the owner's pick after build 111). The PWA's --motion-speedup.
    static let fastSpeedup = 1.75
    /// How much faster than at 60 Hz every length is on this screen: `fastSpeedup` above `paceRate`, else 1.
    static var speed: Double { Refresh.rate > paceRate ? fastSpeedup : 1 }
    /// Settings › Motion: every length of the app's own times the one picked (the lengths above are Default, 1; each
    /// step a little slower or faster). Read on each move, so a pick shows at once. The owner's pick (2026-11-10): at
    /// the PWA's Default (1.15, now Slower) the app read as too slow, so Default is 1 again, in even steps.
    static let speedKey = "motionSpeed"
    static let speeds: [(name: String, scale: Double)] = [("Slower", 1.15), ("Slow", 1.07), ("Default", 1), ("Fast", 0.93), ("Faster", 0.87)]
    static let defaultSpeed = 1.0
    /// The pick kept, or Default for none or one no longer listed (1.32, 1.23 from before).
    static func picked(_ kept: Double?) -> Double { kept.flatMap { kept in speeds.first { $0.scale == kept }?.scale } ?? defaultSpeed }
    static var pace: Double { AB.pace * picked(UserDefaults.standard.object(forKey: speedKey) as? Double) }
    /// How long a move of `distance` points takes at the app's pace, at the screen's rate: no shorter than `normal`
    /// (a small move still eases), no longer than `travel`: nothing a tap moves takes longer than a page coming in (owner,
    /// 2026-11-09: "some is fast some is slow"; a long move took up to 0.8 s, as the PWA). -ab-fixed: as long as `travel`.
    static func length(_ distance: CGFloat) -> Double {
        guard !AB.fixedPace else { return travel }
        // iOS's spring without bounce over d seconds peaks at 2π/(e·d) of its distance a second.
        let even = Double(abs(distance)) * 2 * .pi / (exp(1) * step * min(Refresh.rate, paceRate))
        return min(max(even * pace / speed, normal), travel)
    }
    /// iOS's own: no bounce, a gentle start. The PWA's 0.24 s bezier put half the way into 3 frames at 60 Hz (up to
    /// 131 pt a frame on a sheet), then crawled: it read as a low frame rate. This spring, as long, moves ~95 pt a frame at most.
    static var move: Animation { .smooth(duration: normal) }
    /// What goes away by fading alone: --motion-fast on an even curve (the PWA's --ease-fade), so it never snaps.
    static var fade: Animation { .easeInOut(duration: fast) }
    /// The PWA's --ease on the iPhone: most of the way in its first frames, then settling. A pop runs on it, so what
    /// just happened shows at once (on `move`'s gentle start a ✓ stayed hidden ~150 ms).
    static let ease = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.3, y: 0.45), endControlPoint: UnitPoint(x: 0.1, y: 1))
    /// Reduce Motion is on: everything shows at once.
    @MainActor static var still: Bool { UIAccessibility.isReduceMotionEnabled }

    /// A tap's change, moving as the PWA's list motion does: the whole app in one move, so a row that moved glides
    /// there, a new one is uncovered (`.row`), a card grows round what it opens, and whatever sits under them moves in
    /// step (moved one list at a time, the parts under it jumped). Text changes in place (Shell's contentTransition).
    /// A finger's own move (an arranged row let go, typing) changes without it.
    /// Callable from the model (not main-actor isolated), whose changes all run on the main thread.
    static func tap(_ change: () -> Void) {
        MainActor.assumeIsolated { if still || AB.stillTap { change() } else { Refresh.hold(travel); withAnimation(move, change) } }
    }
}

extension AnyTransition {
    /// A list's row (or what a card opens) coming or going: uncovered from its top down and faded in as what's under it
    /// makes room, wiped away from below and faded out as what's under it comes up (the PWA's fade and resize; at full
    /// strength from the first frame it read as a curtain over the cards still sliding), by a clip on the row alone (the PWA's lesson: a box moved
    /// one way and its contents the other ran out of step). Its edge never passes the top of the row gliding by, so
    /// its text never shows over that row's.
    static let row = uncover.combined(with: .opacity)
    /// The uncover alone, at full strength: what a card opens under its line (the PWA's resize fades nothing).
    static let uncover = AnyTransition(Uncover())
    /// Something that comes in because it just happened (a new best's note): its part marked `popsIn()` pops as it
    /// arrives. Shown with what holds it (a card opened), it shows as it is.
    static let pop = AnyTransition(PopIn())
    /// A filtered list's rows (the PWA's swap): what leaves fades out first, then what's new rises in, so no two rows
    /// ever pass through each other. A row that stays on its spot (the same id) stays as it is.
    @MainActor static var swap: AnyTransition {
        Motion.still ? .identity : .asymmetric(
            insertion: .offset(y: Space.s2).combined(with: .opacity).animation(Motion.move.delay(Motion.fast)),
            removal: .opacity.animation(Motion.fade))
    }
    /// A sheet or the question: up from below the screen's edge (its own height takes it there), back down as it goes.
    static func sheet(_ on: Bool) -> AnyTransition { on ? .move(edge: .bottom).animation(Motion.move) : .identity }
    /// The dim behind a sheet.
    static func dim(_ on: Bool) -> AnyTransition { on ? .opacity.animation(Motion.move) : .identity }
    /// A pill (the toast, the rest timer): `y` from where it sits (past the screen's edge) and faded, back as it goes.
    static func rise(_ y: CGFloat, _ on: Bool) -> AnyTransition {
        on ? .offset(y: y).animation(Motion.move).combined(with: .opacity.animation(Motion.move)) : .identity
    }
}

extension View {
    /// Animates this layer's parts coming and going, only in the update where `value` changes: the app stays
    /// instant otherwise (Shell turns animations off), so nothing else on screen moves with them.
    func motion(on value: some Equatable, _ on: Bool) -> some View { transaction(value: value) { if on { $0.animation = Motion.move } } }

    /// Something that just happened (a set done, a new best, an exercise picked) swells a little and settles, each time
    /// `trigger` turns true (the PWA's pop: from --pop-from, over to --pop-over).
    func pops(when trigger: Bool) -> some View { modifier(Pop(on: trigger)) }
    /// The part that pops when what holds it comes in by `.pop`.
    func popsIn() -> some View { modifier(PopsIn()) }
    /// `.uncover` for a part that stays built: shown, or cut away to nothing from below.
    func uncovered(_ open: Bool) -> some View { clipShape(Uncover.Cut(open: open ? 1 : 0)) }

    /// A part of a screen that comes in a step at a time (the recap, the first screen; the PWA's .celebrate and
    /// .arrive): up from Space.s6 and faded as it shows, `order` half a --motion-fast after the one before.
    func rises(_ order: Int) -> some View { modifier(Rise(order: order)) }
    /// A mark on such a screen (a new best, the emblem): hidden, then it pops `after` seconds of it showing.
    func popsOnShow(after delay: Double = 0) -> some View { modifier(PopOnShow(delay: delay)) }
}

/// A row's clip for `.row`: open (1) or shut (0) from its top. It reaches past the row's sides, top and (open) bottom
/// by a card's shadow, so a shown row is never cut; shut, its bottom stays behind the edge of what slides past.
private struct Uncover: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content.clipShape(Cut(open: phase.isIdentity ? 1 : 0))
    }

    struct Cut: Shape {
        var open: CGFloat
        var animatableData: CGFloat {
            get { open }
            set { open = newValue }
        }

        func path(in rect: CGRect) -> Path {
            let shadow = Space.s6
            let height = (rect.height + shadow) * open + (open >= 1 ? shadow : 0)
            return Path(CGRect(x: rect.minX - shadow, y: rect.minY - shadow, width: rect.width + shadow * 2, height: height))
        }
    }
}

/// `.pop`: tells what it holds when it has just come in (false while it's coming, true once there).
private struct PopIn: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content.environment(\.arrived, phase.isIdentity)
    }
}

private struct PopsIn: ViewModifier {
    @Environment(\.arrived) private var arrived

    func body(content: Content) -> some View { content.pops(when: arrived) }
}

extension EnvironmentValues {
    /// Set by `.pop`; true everywhere else, so nothing pops that didn't just come in.
    @Entry var arrived = true
}

private struct Rise: ViewModifier {
    let order: Int
    @State private var shown = false

    func body(content: Content) -> some View {
        let up = shown || Motion.still
        content.offset(y: up ? 0 : Space.s6).opacity(up ? 1 : 0)
            .onAppear { withAnimation(Motion.move.delay(Double(order) * Motion.fast / 2)) { shown = true } }
    }
}

private struct PopOnShow: ViewModifier {
    let delay: Double
    @State private var shown = false

    func body(content: Content) -> some View {
        content.modifier(Pop(on: shown, waits: true, delay: delay)).onAppear { shown = true }
    }
}

struct Pop: ViewModifier {
    let on: Bool
    /// Hidden until it plays (it pops in rather than swelling from where it was).
    var waits = false
    /// Seconds hidden (at --pop-from) before it swells.
    var delay = 0.0
    /// The PWA's --pop-from and --pop-over; it swells to its overshoot (and is fully shown) 60% of the way.
    static let from = 0.6, over = 1.15, peak = 0.6

    func body(content: Content) -> some View {
        // Turning false (or with Reduce Motion) it stays as it is.
        let plays = on && !Motion.still
        // How far through (0 to 1) on the PWA's curve, its scale and fade straight lines between keyframes as a web
        // animation's are.
        content.keyframeAnimator(initialValue: waits && !Motion.still ? 0.0 : 1, trigger: on) { view, done in
            view.scaleEffect(Self.scale(done)).opacity(min(1, done / Self.peak))
        } keyframes: { _ in
            KeyframeTrack {
                MoveKeyframe(plays ? 0.0 : 1)
                LinearKeyframe(plays ? 0.0 : 1, duration: plays ? delay : 0)
                LinearKeyframe(1.0, duration: plays ? Motion.normal : 0, timingCurve: Motion.ease)
            }
        }
    }

    static func scale(_ done: Double) -> Double {
        done < peak ? from + (over - from) * done / peak : over + (1 - over) * (done - peak) / (1 - peak)
    }
}

enum Radius {
    static let small: CGFloat = 4, inner: CGFloat = 12, card: CGFloat = 18, sheet: CGFloat = 28
    /// A segment that wraps onto rows (the picker's muscles) rounds like this, not as a pill.
    static let wrap: CGFloat = 22
    /// A chart key's swatch.
    static let key: CGFloat = 2
}

enum Corner {
    case small, inner, card, sheet, wrap, pill

    /// iOS's own rounded box: drawn without working out a path on the CPU.
    var shape: RoundedRectangle {
        switch self {
        case .small: RoundedRectangle(cornerRadius: Radius.small, style: .continuous)
        case .inner: RoundedRectangle(cornerRadius: Radius.inner, style: .continuous)
        case .card: RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        case .sheet: RoundedRectangle(cornerRadius: Radius.sheet, style: .continuous)
        case .wrap: RoundedRectangle(cornerRadius: Radius.wrap, style: .continuous)
        // Fully round ends; a circle when square.
        case .pill: RoundedRectangle(cornerRadius: .greatestFiniteMagnitude, style: .circular)
        }
    }
}

/// The PWA's t-12 to t-32: size, line height and weight, growing with the system text size. The names are the design
/// canvas's steps, not the sizes (t14 is 15, t16 is 17). `button` is the words on a button (the PWA's --text-button).
enum TextStyle {
    case t12, t14, t16, t20, t28, t32, button

    var size: CGFloat {
        switch self { case .t12: 12; case .t14: 15; case .t16: 17; case .t20: 20; case .t28: 28; case .t32: 32; case .button: 16 }
    }
    var lineHeight: CGFloat {
        switch self { case .t12: 16; case .t14: 20; case .t16, .button: 22; case .t20: 28; case .t28: 34; case .t32: 40 }
    }
    var weight: Font.Weight {
        switch self { case .t12, .t16, .button: .semibold; case .t14: .regular; case .t20, .t28, .t32: .bold }
    }
    /// t-32 sits a little tighter (-0.01em).
    var tracking: CGFloat { self == .t32 ? -size / 100 : 0 }
    var relative: Font.TextStyle {
        switch self { case .t12: .caption; case .t14: .subheadline; case .t16: .headline; case .t20: .title3; case .t28: .title; case .t32: .largeTitle; case .button: .callout }
    }
}

/// A text style at the system text size: the font, and the PWA's line height made up around the font's own (half
/// above, half below, and between lines).
private struct Typeset: ViewModifier {
    @ScaledMetric var size: CGFloat
    @ScaledMetric var line: CGFloat
    let weight: Font.Weight
    let tracking: CGFloat

    init(_ style: TextStyle) {
        _size = ScaledMetric(wrappedValue: style.size, relativeTo: style.relative)
        _line = ScaledMetric(wrappedValue: style.lineHeight, relativeTo: style.relative)
        weight = style.weight
        tracking = style.tracking
    }

    func body(content: Content) -> some View {
        let natural = UIFont.systemFont(ofSize: size, weight: UIFont.Weight(weight)).lineHeight
        let extra = max(0, line - natural)
        content.font(.system(size: size, weight: weight)).tracking(tracking)
            .lineSpacing(extra).padding(.vertical, extra / 2)
    }
}

private extension UIFont.Weight {
    init(_ weight: Font.Weight) {
        switch weight {
        case .semibold: self = .semibold
        case .bold: self = .bold
        default: self = .regular
        }
    }
}

extension View {
    func type(_ style: TextStyle) -> some View { modifier(Typeset(style)) }
}

/// The page backdrop: one flat colour.
struct Backdrop: View {
    var body: some View { Palette.background.ignoresSafeArea() }
}

/// What RAISED and SUNK are drawn with, beside their fills (the PWA's --shine, --rim, --drop and --shadow-sunk).
enum Depth {
    /// RAISED's small soft shadow: how dark, how soft, how far down.
    static let drop = 0.45, dropRadius: CGFloat = 4, dropY: CGFloat = 3
    /// The light line along a RAISED top edge fades to this, this share of the way down.
    static let edgeEnd = 0.04, edgeStop = 0.12
    /// SUNK's inner shadow at its top: how dark, how soft, how far down; and its faint rim.
    static let well = 0.65, wellRadius: CGFloat = 1.5, wellY: CGFloat = 1, rim = 0.03
    /// A field's ring (focused, wrong): twice the hairline.
    static let ring = Size.hairline * 2
}

/// RAISED: the shade, a light line along the top edge, a small soft shadow drawn from the shape alone.
struct Raised: ViewModifier {
    let surface: Surface
    let corner: Corner

    func body(content: Content) -> some View {
        let shape = corner.shape
        let shade = LinearGradient(colors: surface.shade, startPoint: .top, endPoint: .bottom)
        let fade = LinearGradient(stops: [.init(color: .white.opacity(surface.edge), location: 0),
                                          .init(color: .white.opacity(Depth.edgeEnd), location: Depth.edgeStop)], startPoint: .top, endPoint: .bottom)
        // The edge line as three plain fills (shade, the fading white over it, the shade again 1 pt in): no mask or
        // stroke, so no offscreen pass per card.
        content.background {
            if AB.flatSurfaces { shape.fill(Palette.well) } else {
                shape.fill(shade)
                    .shadow(color: .black.opacity(AB.noShadow ? 0 : Depth.drop), radius: AB.noShadow ? 0 : Depth.dropRadius, y: AB.noShadow ? 0 : Depth.dropY)
                    .overlay(shape.fill(fade))
                    .overlay(shape.inset(by: Size.hairline).fill(shade))
                    .drawingGroup(when: AB.surfaceGroup)
            }
        }
    }
}

/// SUNK: the dark well with a soft inner shadow at its top; a ring (green focused, red wrong) when given.
struct Sunk: ViewModifier {
    let corner: Corner
    var ring: Color?

    func body(content: Content) -> some View {
        let shape = corner.shape
        content.background {
            if AB.flatSurfaces { shape.fill(Palette.well) } else {
                Group {
                    if AB.noInner { shape.fill(Palette.well) } else { shape.fill(Palette.well.shadow(.inner(color: .black.opacity(Depth.well), radius: Depth.wellRadius, y: Depth.wellY))) }
                }
                .overlay(shape.strokeBorder(ring ?? .white.opacity(Depth.rim), lineWidth: ring == nil ? Size.hairline : Depth.ring))
                .drawingGroup(when: AB.surfaceGroup)
            }
        }
    }
}

extension View {
    func raised(_ surface: Surface = .card, _ corner: Corner = .card) -> some View { modifier(Raised(surface: surface, corner: corner)) }
    func sunk(_ corner: Corner = .inner, ring: Color? = nil) -> some View { modifier(Sunk(corner: corner, ring: ring)) }
    /// A card's insides: 16 all round.
    func pad() -> some View { padding(Space.s4) }
}

/// How a pressed button answers: it dips a little and springs back (the PWA's button:active; at once with Reduce
/// Motion). Disabled ones don't answer. The move is set here: its screen turns every other one off (Calm).
private struct Pressed: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        let move: Animation? = Motion.still ? nil : .smooth(duration: Motion.fast)
        return content.scaleEffect(on ? Press.scale : 1)
            .transaction(value: on) { $0.animation = move }
            .modifier(Readies(on: on))
    }
}

extension EnvironmentValues {
    /// What a button opens, built while it's held (`readies`).
    @Entry var ready: (() -> Void)? = nil
}

extension View {
    /// Builds what this button opens while the finger is still down (a tap is ~100-150 ms from down to up), so the
    /// tap itself only shows it: built in the tap's frame, a page or sheet waited 30-50 ms to move (builds 124-126).
    /// Only for a button whose action opens just that.
    func readies(_ ready: @escaping () -> Void) -> some View { environment(\.ready, ready) }
}

/// A held button builds what it opens (see readies); let go without opening it, it's thrown away. A button in a list
/// is held only once the list knows it isn't a scroll, so a scroll builds nothing.
private struct Readies: ViewModifier {
    @Environment(\.ready) private var ready
    @Environment(AppModel.self) private var model: AppModel?
    let on: Bool
    func body(content: Content) -> some View {
        if let ready, let model, !AB.oldWay {
            content.onChange(of: on) { _, now in
                // The tap runs as the finger lifts, in the same pass: by the next one what wasn't opened is unused.
                if now { ready() } else { DispatchQueue.main.async { model.unready() } }
            }
        } else {
            content
        }
    }
}

/// A disabled control, card or row fades, as the PWA's button:disabled (the main button has its own look).
private struct Faded: ViewModifier {
    @Environment(\.isEnabled) private var enabled
    var keep = false
    func body(content: Content) -> some View { content.opacity(enabled || keep ? 1 : Press.faded) }
}

/// The screen's main action: the green pill. `compact` beside other controls: a control's height, as wide as its words.
struct PrimaryStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .type(.button).fontWeight(.bold)
            .foregroundStyle(enabled ? Palette.onGreen : Palette.muted)
            .padding(.horizontal, Pad.primary)
            .frame(maxWidth: compact ? nil : .infinity, minHeight: compact ? Size.control : Size.primary)
            .modifier(Fill(enabled: enabled))
            .modifier(Pressed(on: configuration.isPressed && enabled))
    }

    /// Disabled, it stays solid in a control's shade (see-through, the list showed through it).
    private struct Fill: ViewModifier {
        let enabled: Bool
        func body(content: Content) -> some View {
            if enabled { content.raised(.green, .pill) } else { content.raised(.control, .pill) }
        }
    }
}

/// Every other button: a raised control pill; `danger` says it deletes, in red.
struct SecondaryStyle: ButtonStyle {
    var danger = false
    var height = Size.control
    /// As wide as its words (a sheet's Done), not the row.
    var hug = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .type(.button)
            .foregroundStyle(danger ? Palette.danger : Palette.text)
            .padding(.horizontal, hug ? Pad.secondary : 0)
            .frame(maxWidth: hug ? nil : .infinity, minHeight: height)
            .raised(.control, .pill)
            .modifier(Pressed(on: configuration.isPressed))
            .modifier(Faded())
    }
}

/// A row inside a card: it lights up while pressed, as iOS lists do (it doesn't dim or shrink inside its card). One
/// that can't act now (Remove last set at one set) fades; a `still` one, with only nothing to open, stays solid.
struct RowStyle: ButtonStyle {
    var still = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(configuration.isPressed ? Palette.wash : .clear).modifier(Faded(keep: still))
            .modifier(Readies(on: configuration.isPressed))
    }
}

/// A whole card that opens something.
struct CardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.modifier(Pressed(on: configuration.isPressed)).modifier(Faded()) }
}

/// The Track mark: the hex dumbbell turned 45 degrees (ui/icons.tsx Mark), never green.
struct TrackMark: View {
    var size: CGFloat = IconSize.logo

    var body: some View {
        Canvas { context, canvas in
            let unit = canvas.width / 24
            context.translateBy(x: canvas.width / 2, y: canvas.height / 2)
            context.rotate(by: .degrees(-45))
            context.translateBy(x: -canvas.width / 2, y: -canvas.height / 2)
            let r = { (x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat) in CGRect(x: x * unit, y: y * unit, width: w * unit, height: h * unit) }
            // The two hex plates, each with a slot down its middle.
            for (left, slot) in [(CGFloat(0.8), CGFloat(4.65)), (16.2, 18.45)] {
                var plate = Path()
                let w: CGFloat = 7
                plate.move(to: CGPoint(x: left * unit, y: 8.2 * unit))
                plate.addLine(to: CGPoint(x: (left + 2.4) * unit, y: 5.8 * unit))
                plate.addLine(to: CGPoint(x: (left + 4.6) * unit, y: 5.8 * unit))
                plate.addLine(to: CGPoint(x: w * unit + left * unit, y: 8.2 * unit))
                plate.addLine(to: CGPoint(x: w * unit + left * unit, y: 15.8 * unit))
                plate.addLine(to: CGPoint(x: (left + 4.6) * unit, y: 18.2 * unit))
                plate.addLine(to: CGPoint(x: (left + 2.4) * unit, y: 18.2 * unit))
                plate.addLine(to: CGPoint(x: left * unit, y: 15.8 * unit))
                plate.closeSubpath()
                plate.addRect(r(slot, 7.4, 0.9, 9.2))
                context.fill(plate, with: .foreground, style: FillStyle(eoFill: true))
            }
            for x in [CGFloat(7.2), 15.4] { context.fill(Path(roundedRect: r(x, 9.4, 1.4, 5.2), cornerRadius: 0.5 * unit), with: .foreground) }
            var handle = Path(r(8.2, 10.3, 7.6, 3.4))
            handle.addRect(r(10.35, 10.9, 1, 2.2))
            handle.addRect(r(12.65, 10.9, 1, 2.2))
            context.fill(handle, with: .foreground, style: FillStyle(eoFill: true))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Every icon, by the PWA's names: SF Symbols at its sizes.
enum Icon: String {
    case home = "house", history = "calendar", progress = "chart.bar", rank = "medal", back = "chevron.left",
         next = "chevron.right", down = "chevron.down", up = "chevron.up", arrange = "arrow.up.arrow.down",
         grip = "line.3.horizontal", plus = "plus", check = "checkmark", close = "xmark", alert = "exclamationmark.circle",
         play = "play.fill", search = "magnifyingglass", filter = "line.3.horizontal.decrease", more = "ellipsis",
         trash = "trash", settings = "gearshape", minus = "minus", warning = "exclamationmark.triangle",
         badge = "rosette", data = "cylinder", account = "person", about = "info.circle"

    func image(_ size: CGFloat = IconSize.regular, bold: Bool = false) -> some View {
        Image(systemName: rawValue).font(.system(size: size, weight: bold ? .bold : .semibold))
    }
}

extension View {
    /// A floating part (nav pill, rest timer, toast, docked button) `floatingGap` above the SCREEN's bottom edge, over
    /// the home indicator's strip as iOS's own floating bars sit (owner: not lifted above it as on Android). For a view
    /// laid out inside the bottom safe area.
    func floatingBottom(_ above: CGFloat = 0) -> some View { padding(.bottom, floatingGap + above - homeIndicator) }

    /// Marks this as the bar floating at the bottom of a covering screen (the rest timer, a page's docked button), so
    /// the pill sits above it as the PWA's does over .nav and .dock.
    func floatingBar(_ height: CGFloat) -> some View { preference(key: FloatingBar.self, value: height) }
}

/// The tallest bar floating at the bottom of what shows (see floatingBar); 0 when none.
struct FloatingBar: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Track's window.
@MainActor var keyWindow: UIWindow? { UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first }

/// The status bar's height, where content scrolling up fades out (see Shell).
@MainActor var statusBarHeight: CGFloat { keyWindow?.safeAreaInsets.top ?? 0 }

/// How far floating parts sit above the screen's bottom edge: where iOS's own tab bars sit (owner: 16 sat lower than
/// other apps').
let floatingGap = Space.s6

/// The home indicator's strip (0 on a phone with a home button), never the keyboard.
@MainActor var homeIndicator: CGFloat { keyWindow?.safeAreaInsets.bottom ?? 0 }

// MARK: Words and numbers, as the PWA's fmt.ts

/// A total weight in the chosen unit, whole, grouped: "10,805".
func weight(_ kg: Double, _ unit: TrackCore.Settings.Unit) -> String {
    (kg * (unit == .lb ? Limits.poundsPerKilogram : 1)).formatted(.number.precision(.fractionLength(0)))
}

/// Now to the minute: what a memo that depends on the time is redone with, once a minute rather than every redraw.
func minuteStamp(_ millis: Int) -> Int { millis / 60_000 }

/// A set: "82.5 kg × 7".
func setText(_ set: TrainingSet, _ unit: TrackCore.Settings.Unit) -> String {
    "\(TrainingSet.display(kg: set.kg ?? 0, unit: unit)) \(unit.rawValue) × \(set.reps ?? 0)"
}

/// What an exercise trains, for its line: its first muscle group, or "Exercise" when Track can't tell.
func muscleLabel(_ groups: [String]) -> String { groups.first ?? "Exercise" }

/// "1 exercise", "3 sets".
func count(_ value: Int, _ noun: String) -> String { "\(value) \(noun)\(value == 1 ? "" : "s")" }

/// " · " between facts on one line.
let dot = " · "

/// "0:42" or "1:05:09" since a start, at `now`.
func elapsed(_ start: Int, _ now: Date) -> String {
    let seconds = max(0, Int(now.timeIntervalSince1970) - start / 1000)
    return seconds >= 3600 ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
        : String(format: "%d:%02d", seconds / 60, seconds % 60)
}

/// "1:30".
func clock(_ seconds: Int) -> String { String(format: "%d:%02d", seconds / 60, seconds % 60) }

/// "today", "yesterday", "3 days ago": calendar days, so last night is yesterday this morning.
func ago(_ time: Int, now: Int = nowMillis()) -> String {
    let day = { (t: Int) in Calendars.local.startOfDay(for: Date(timeIntervalSince1970: Double(t) / 1000)) }
    let days = Calendars.local.dateComponents([.day], from: day(time), to: day(now)).day ?? 0
    return days < 1 ? "today" : days == 1 ? "yesterday" : "\(days) days ago"
}

extension FormatStyle where Self == Date.FormatStyle {
    /// Dates as the PWA writes them, in English and the Gregorian calendar whatever the phone's region ("Sep 23").
    static var gregorian: Date.FormatStyle { Date.FormatStyle(locale: Locale(identifier: "en"), calendar: Calendars.local, timeZone: .current) }
}
