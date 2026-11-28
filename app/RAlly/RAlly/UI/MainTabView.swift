import SwiftUI
#if os(iOS)
import UIKit
#endif

enum MainTab: String, CaseIterable, Identifiable, Hashable {
    case run = "run"
    case activity = "activity"
    case profile = "profile"
    case corner = "corner"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .run: return "RUN"
        case .activity: return "ACTIVITY"
        case .profile: return "PROFILE"
        case .corner: return "CORNER"
        }
    }

    /// Tab item title (Title Case) for UIKit label matching under Liquid Glass.
    var tabItemTitle: String {
        switch self {
        case .run: return "Run"
        case .activity: return "Activity"
        case .profile: return "Profile"
        case .corner: return "Corner"
        }
    }

    var icon: String {
        switch self {
        case .run: return "figure.run"
        case .activity: return "chart.bar.xaxis"
        case .profile: return "person.crop.circle"
        case .corner: return "slider.horizontal.3"
        }
    }
}

struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(AccountKeys.dayCoachPending) private var dayCoachPending = false

    var body: some View {
        @Bindable var model = model
        ZStack {
            // System TabView → floating Liquid Glass tab bar on iOS 26 (Apple default).
            // Keep content on the canvas; chrome stays on the system glass layer.
            TabView(selection: $model.selectedTab) {
                HomeView()
                    .tabItem {
                        Label(MainTab.run.tabItemTitle, systemImage: MainTab.run.icon)
                    }
                    .tag(MainTab.run)

                ActivityView()
                    .tabItem {
                        Label(MainTab.activity.tabItemTitle, systemImage: MainTab.activity.icon)
                    }
                    .tag(MainTab.activity)

                ProfileView()
                    .tabItem {
                        Label(MainTab.profile.tabItemTitle, systemImage: MainTab.profile.icon)
                    }
                    .tag(MainTab.profile)

                SettingsView()
                    .tabItem {
                        Label(MainTab.corner.tabItemTitle, systemImage: MainTab.corner.icon)
                    }
                    .tag(MainTab.corner)
            }
            .tint(Theme.ember)
            .toolbarBackground(.ultraThinMaterial, for: .tabBar)
            // Minimize skipped (d·ally never shipped it); coach Activity frames stay stable.
            .onChange(of: model.selectedTab) { _, _ in
                Haptics.selection()
                refreshTabAnchors()
            }

            // Invisible bridge: deep-walk UITabBar so coach can light Activity under Liquid Glass nesting.
            TabBarAnchorBridge()
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            if dayCoachPending {
                RunCoachOverlay()
                    .zIndex(50)
            }
        }
        .ignoresSafeArea(.keyboard)
        .onAppear {
            // Let the system tab bar finish laying out before reading frames.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                refreshTabAnchors()
            }
        }
    }

    private func refreshTabAnchors() {
        #if os(iOS)
        if let frame = TabBarFrameFinder.globalFrame(matchingTitle: MainTab.activity.tabItemTitle)
            ?? TabBarFrameFinder.globalFrame(matchingTitle: MainTab.activity.title) {
            RunCoachAnchorStore.shared.update(.activityTab, frame: frame)
        }
        #endif
    }
}

// MARK: - UIKit deep walk (Liquid Glass nests tab buttons)

#if os(iOS)
private struct TabBarAnchorBridge: UIViewRepresentable {
    func makeUIView(context: Context) -> BridgeView {
        let v = BridgeView()
        v.onLayout = {
            if let frame = TabBarFrameFinder.globalFrame(matchingTitle: MainTab.activity.tabItemTitle)
                ?? TabBarFrameFinder.globalFrame(matchingTitle: MainTab.activity.title) {
                RunCoachAnchorStore.shared.update(.activityTab, frame: frame)
            }
        }
        return v
    }

    func updateUIView(_ uiView: BridgeView, context: Context) {
        uiView.onLayout?()
    }

    final class BridgeView: UIView {
        var onLayout: (() -> Void)?
        override func layoutSubviews() {
            super.layoutSubviews()
            onLayout?()
        }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            DispatchQueue.main.async { [weak self] in self?.onLayout?() }
        }
    }
}

/// Shared with RunCoach so Activity spotlight can deep-walk nested Liquid Glass tab buttons.
@MainActor
enum TabBarFrameFinder {
    /// Walks nested Liquid Glass chrome to find a tab button by accessibility / label text.
    static func globalFrame(matchingTitle title: String) -> CGRect? {
        let needle = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return nil }
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows where !window.isHidden {
                if let bar = findTabBar(in: window) {
                    if let match = findButton(in: bar, title: needle) {
                        return match.convert(match.bounds, to: nil)
                    }
                }
            }
        }
        return nil
    }

    private static func findTabBar(in root: UIView) -> UITabBar? {
        if let bar = root as? UITabBar { return bar }
        for child in root.subviews {
            if let found = findTabBar(in: child) { return found }
        }
        return nil
    }

    private static func findButton(in root: UIView, title: String) -> UIView? {
        let className = String(describing: type(of: root))
        let looksLikeTabButton =
            className.contains("TabBarButton")
            || className.contains("UITabBarButton")
            || root is UIControl

        if looksLikeTabButton, labelMatches(root, title: title) {
            return root
        }
        for child in root.subviews {
            if let found = findButton(in: child, title: title) { return found }
        }
        // Also match by accessibility label on any nested view, then return nearest control-ish ancestor.
        if let label = root.accessibilityLabel?.lowercased(), label.contains(title) {
            return nearestButtonish(root)
        }
        return nil
    }

    private static func labelMatches(_ view: UIView, title: String) -> Bool {
        if let a = view.accessibilityLabel?.lowercased(), a.contains(title) { return true }
        if let button = view as? UIButton {
            if let t = button.title(for: .normal)?.lowercased(), t.contains(title) { return true }
        }
        for child in view.subviews {
            if let label = child as? UILabel, let text = label.text?.lowercased(), text.contains(title) {
                return true
            }
            if labelMatches(child, title: title) { return true }
        }
        return false
    }

    private static func nearestButtonish(_ view: UIView) -> UIView {
        var current: UIView? = view
        while let c = current {
            let name = String(describing: type(of: c))
            if name.contains("TabBarButton") || c is UIControl { return c }
            current = c.superview
        }
        return view
    }
}
#endif
