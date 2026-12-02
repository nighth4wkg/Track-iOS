import SwiftUI
import TrackCore
import UIKit

/// The app after the first screen: its screens in UIKit's page stack (Pages) under the status bar's fade, the toast's
/// place worked out from what's on top, and what the app does as it goes to the background or comes back.
struct Shell: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    /// The keyboard's height (0: down): the toast sits on it rather than over the screen's bar.
    @State private var keyboard: CGFloat = 0

    var body: some View {
        let covered = !model.pages.isEmpty || model.workoutOpen || model.finished != nil
        ZStack {
            PagesView(model: model).ignoresSafeArea()
            StatusFade()
        }
        .onChange(of: covered || keyboard > 0 ? (model.bar > 0 ? model.bar + Space.s3 : 0) : Size.nav + Space.s3, initial: true) { Toasts.shared.above = $1 }
        .onAppear { Toasts.shared.start(model); Sheets.shared.start(model) }
        .background(Backdrop())
        .keyboardHeight($keyboard)
        .onChange(of: phase) { _, now in
            if now == .background { model.saveBeforeSuspend() }
            guard now == .active else { return }
            model.refreshDay()
            if model.training.active != nil, (model.training.restUntil ?? 0) <= nowMillis() { RestLive.idle() }
        }
        // As a rest runs out the Live Activity says Ready: its stale date alone left "Rest 0:00" up.
        .task(id: model.training.restUntil) { await RestLive.readyWhenOver(model.training.restUntil) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in model.refreshDay() }
    }
}

/// The four tabs at the bottom of the page stack, each built once and kept, shown one at a time, under the nav pill.
struct Tabs: View {
    @Environment(AppModel.self) private var model
    /// Covered by a page, the tabs draw nothing new (TabData).
    @Environment(\.shown) private var uncovered
    /// The keyboard's height (0: down): the nav pill steps aside rather than riding up on it.
    @State private var keyboard: CGFloat = 0

    var body: some View {
        ZStack {
            ForEach(AppTab.allCases, id: \.self) { tab in
                let shown = model.tab == tab
                Stage(shown: shown, again: model.swapping ? .none : .left) {
                    TabData(shown: shown && uncovered, live: model.training) { screen(tab) }
                        .environment(\.shown, shown && uncovered)
                        .environment(model)
                        .tint(Palette.accent)
                        .contentTransition(.identity)
                        .transaction { $0.disablesAnimations = true }
                }
                .ignoresSafeArea()
                .allowsHitTesting(shown)
                .accessibilityHidden(!shown)
            }
            if keyboard == 0 {
                NavPill().frame(maxHeight: .infinity, alignment: .bottom).floatingBottom().transition(.identity)
            }
        }
        .keyboardHeight($keyboard)
    }

    @ViewBuilder private func screen(_ tab: AppTab) -> some View {
        switch tab {
        case .home: HomeScreen()
        case .history: HistoryScreen()
        case .progress: ProgressScreen()
        case .rank: RankScreen()
        }
    }
}

extension EnvironmentValues {
    /// This tab or page is the one on screen (all four tabs stay built, and pages under the top one stay too).
    @Entry var shown = true
    /// The training a tab draws (TabData).
    @Entry var tabTraining = Training()
}

/// A tab's training: the live one while it's on screen, the one it last showed while hidden, so a change made
/// elsewhere (a set typed, a split made) doesn't redraw tabs nobody sees. Shown again, it draws the live one.
private struct TabData<Content: View>: View {
    let shown: Bool
    let live: Training
    @ViewBuilder let content: Content
    /// Not observed: keeping the copy mustn't draw anything.
    @State private var kept = Kept()
    private final class Kept { var training: Training? }

    var body: some View {
        if shown || kept.training == nil { kept.training = live }
        return content.environment(\.tabTraining, kept.training ?? live)
    }
}

/// A tab's page (the PWA's .page): one scrolling column, 16 from the edges, its last card two page edges clear of
/// the nav pill. Shown again, it starts from the top, as the PWA's go() does.
struct TabPage<Content: View>: View {
    @Environment(\.shown) private var shown
    @ViewBuilder let content: Content
    @State private var position = ScrollPosition(edge: .top)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.s4)
                .padding(.top, Space.s4)
                .padding(.bottom, Size.nav + floatingGap + Space.s4 * 2 - homeIndicator)
                .frame(maxWidth: Size.column)
                .frame(maxWidth: .infinity)
        }
        .scrollPosition($position)
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: shown) { if shown { position.scrollTo(edge: .top) } }
        .background(Backdrop())
    }
}

/// A page opened over a tab (the PWA's .page.bare): no nav pill, the content 24 clear of the bottom.
struct DeepPage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.s4)
                .padding(.top, Space.s4)
                .padding(.bottom, Space.s6)
                .frame(maxWidth: Size.column)
                .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Backdrop())
    }
}

/// The floating nav pill: four tabs, the chosen one raised behind its own icon and word.
struct NavPill: View {
    @Environment(AppModel.self) private var model
    private static let tabs: [(tab: AppTab, label: String, icon: Icon)] =
        [(.home, "Home", .home), (.history, "History", .history), (.progress, "Progress", .progress), (.rank, "Rank", .rank)]
    private static var items: [(value: AppTab, text: String, icon: (Bool) -> AnyView)] {
        tabs.map { item in (value: item.tab, text: item.label, icon: { (on: Bool) -> AnyView in AnyView(item.icon.image(IconSize.logo, bold: on)) }) }
    }

    var body: some View {
        PillTabs(label: "Tabs", items: Self.items, chosen: model.tab) { model.go($0) }
            .padding(.horizontal, Space.s4)
            .sensoryFeedback(.selection, trigger: model.tab)
    }
}

/// Under the clock and battery: the page colour, fading out just below, so content scrolling up passes under it as on
/// iOS's own pages rather than running into the status bar's text.
private struct StatusFade: View {
    var body: some View {
        let height = statusBarHeight + Space.s4
        LinearGradient(stops: [.init(color: Palette.background, location: statusBarHeight / max(1, height)),
                               .init(color: Palette.background.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
            .frame(height: height)
            .frame(maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension View {
    /// The keyboard's height kept in `height` (0: down).
    func keyboardHeight(_ height: Binding<CGFloat>) -> some View {
        onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { height.wrappedValue = ($0.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect)?.height ?? 0 }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in height.wrappedValue = 0 }
    }
}
