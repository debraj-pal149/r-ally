import SwiftUI
import SwiftData
import GoogleSignIn

@main
struct RAllyApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        AuthService.shared.configureIfNeeded()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(model.appearanceMode.preferredColorScheme)
                .tint(Theme.ember)
                .onAppear {
                    AppearanceMode.applyToWindows(model.appearanceMode)
                    RallyAnalytics.start()
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("--mixpanel-cost-diagnostic") {
                        RallyAnalytics.sendCostDiagnostic()
                    }
                    #endif
                    RallyAnalytics.sync(
                        persona: model.persona.id.rawValue,
                        runnerLevel: model.runnerLevel.rawValue,
                        hasWeight: model.bodyWeightKg != nil,
                        stravaConnected: model.strava.isConnected
                    )
                }
                .onChange(of: model.appearanceMode) { _, mode in
                    AppearanceMode.applyToWindows(mode)
                }
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .active:
                        RallyAnalytics.appDidBecomeActive()
                    case .background:
                        RallyAnalytics.appDidEnterBackground()
                    case .inactive:
                        break
                    @unknown default:
                        break
                    }
                }
                .onOpenURL { url in
                    GIDSignIn.sharedInstance.handle(url)
                }
        }
        .modelContainer(for: [WorkoutSessionRecord.self, RallyMomentRecord.self])
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        NavigationStack {
            switch model.route {
            case .welcome:
                WelcomeView()
            case .onboarding:
                FirstRunFlow()
            case .accessLoading:
                AccessLoadingView()
            case .paywall:
                EvolvePaywallView()
            case .home:
                MainTabView()
            case .live:
                LiveWorkoutView()
            case .summary(let rec):
                SummaryView(record: rec, liveRallies: model.liveRallies)
            case .history:
                HistoryView()
            case .settings:
                SettingsView()
            }
        }
        .preferredColorScheme(model.appearanceMode.preferredColorScheme)
        .tint(Theme.ember)
        .toolbarBackground(.hidden, for: .navigationBar)
        .onAppear {
            AccountController.shared.configure(modelContext: modelContext, appModel: model)
        }
        .onChange(of: model.appearanceMode) { _, mode in
            AppearanceMode.applyToWindows(mode)
        }
    }
}

private struct AccessLoadingView: View {
    var body: some View {
        ZStack {
            Atmosphere(intensity: 0.65)
            VStack(spacing: 18) {
                RallyBrandMark(height: 34)
                ProgressView()
                    .tint(Theme.ember)
                Text("Checking your RALLY access…")
                    .font(Theme.body(14))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .foregroundStyle(Theme.textPrimary)
    }
}
