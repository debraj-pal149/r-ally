import SwiftUI
import SwiftData
import UIKit

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \WorkoutSessionRecord.startedAt, order: .reverse) private var sessions: [WorkoutSessionRecord]
    @AppStorage(AccountKeys.dayCoachPending) private var dayCoachPending = false
    @AppStorage(RunCoach.stepKey) private var dayCoachStep = 0
    @State private var scrollTarget: String?
    @State private var homeTagline = HomeTaglineRotation.current()
    @StateObject private var appleWatch = AppleWatchConnectionManager.shared
    @State private var showAppleWatchSetup = false
    @State private var showAppleWatchStart = false
    @State private var access = AccessController.shared
    @State private var startError: String?
    @State private var calendarScrollOffset: CGFloat = 0
    @State private var calendarRestOffset: CGFloat = 0
    @State private var calendarSettled = false
    @State private var calendarHeaderHidden = false
    private let taglineRefreshTimer = Timer.publish(
        every: TimeInterval(HomeTaglineConfig.rotationCheckIntervalSeconds),
        on: .main,
        in: .common
    ).autoconnect()

    private var liveSessions: [WorkoutSessionRecord] {
        sessions.filter { $0.deletedAt == nil }
    }

    /// Extra air above the system tab bar safe area.
    private let chromeReserve: CGFloat = 16
    /// Intentional glimpse of the next section above the floating glass tab bar.
    private let foldPeek: CGFloat = 16

    var body: some View {
        ZStack {
            Atmosphere(intensity: 1.35)
            RadialGradient(
                colors: [Theme.blueHour.opacity(0.32), Color.clear],
                center: UnitPoint(x: 0.0, y: 0.45),
                startRadius: 4,
                endRadius: 360
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            GeometryReader { geo in
                let firstViewportH = max(520, geo.size.height - chromeReserve - foldPeek)

                ScrollViewReader { proxy in
                    VStack(alignment: .leading, spacing: 0) {
                        brandMark
                            .padding(.top, 8)
                            .padding(.horizontal, 22)

                        HomeRunCalendarView.weekdayHeader
                            .padding(.horizontal, 22)
                            .padding(.top, 18)
                            .opacity(calendarHeaderHidden ? 0 : 1)
                            .frame(height: calendarHeaderHidden ? 0 : nil)
                            .clipped()

                        ScrollView(showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 0) {
                                HomeCalendarScrollController(
                                    restOffset: calendarRestOffset,
                                    enabled: calendarSettled && !liveSessions.isEmpty
                                ) { offset in
                                    if !calendarSettled {
                                        calendarScrollOffset = offset
                                    }
                                    let hideHeader = calendarSettled && offset > calendarRestOffset + 24
                                    if hideHeader != calendarHeaderHidden {
                                        calendarHeaderHidden = hideHeader
                                    }
                                }
                                .frame(height: 0)

                                firstViewport(height: firstViewportH)

                                VStack(alignment: .leading, spacing: 16) {
                                    RallyCallSection(showCustomRow: true)
                                        .id("rallyCall")

                                    PersonaPicker(preview: true, source: "home", style: .list)
                                        .id("coaches")

                                    if let last = liveSessions.first {
                                        lastCard(last)
                                    }
                                }
                                .padding(.horizontal, 22)
                                .padding(.top, 14)
                                .padding(.bottom, chromeReserve + 24)
                            }
                        }
                        .onAppear {
                            settleCalendar(using: proxy)
                        }
                        .onChange(of: liveSessions.count) { _, _ in
                            settleCalendar(using: proxy)
                        }
                        .onChange(of: scrollTarget) { _, target in
                            guard let target else { return }
                            withAnimation(Theme.spring) {
                                proxy.scrollTo(target, anchor: .top)
                            }
                            scrollTarget = nil
                        }
                        .opacity(calendarSettled || liveSessions.isEmpty ? 1 : 0)
                    }
                }
            }
        }
        .foregroundStyle(Theme.textPrimary)
        .navigationBarHidden(true)
        .onAppear {
            model.distanceUnit = DistanceUnit.detect()
            model.refreshHistory(from: Array(liveSessions))
            if let target = model.pendingHomeScroll {
                scrollTarget = target
                model.pendingHomeScroll = nil
            }
        }
        .onChange(of: model.pendingHomeScroll) { _, target in
            guard let target else { return }
            scrollTarget = target
            model.pendingHomeScroll = nil
        }
        .onReceive(taglineRefreshTimer) { now in refreshTagline(now: now) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            refreshTagline()
            appleWatch.refresh()
        }
        .sheet(isPresented: $showAppleWatchSetup) { AppleWatchSetupSheet() }
        .sheet(isPresented: $showAppleWatchStart) {
            AppleWatchStartSheet(
                retry: startWithAppleWatch,
                cancel: {
                    appleWatch.resetWorkoutState()
                    showAppleWatchStart = false
                    Task { await access.cancelAuthorizedRun() }
                }
            )
        }
        .alert("RALLY", isPresented: Binding(
            get: { startError != nil },
            set: { if !$0 { startError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(startError ?? "")
        }
    }

    private func settleCalendar(using proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            proxy.scrollTo("calendar.rest", anchor: .top)
            Task { @MainActor in
                for _ in 0..<12 {
                    try? await Task.sleep(for: .milliseconds(50))
                    if calendarScrollOffset > 1 {
                        calendarRestOffset = calendarScrollOffset
                        calendarSettled = true
                        return
                    }
                }
                calendarRestOffset = calendarScrollOffset
                calendarSettled = true
            }
        }
    }

    // MARK: - First viewport

    private func firstViewport(height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HomeRunCalendarView(
                sessions: liveSessions,
                onOpenSession: { session in
                    model.route = .summary(session)
                }
            )
            .padding(.top, 10)

            Spacer(minLength: 36)

            VStack(alignment: .leading, spacing: 0) {
                hero
                metaLine
                    .padding(.top, 12)

                if model.llmOffline {
                    llmBanner.padding(.top, 12)
                }
                if let block = model.startBlockedReason {
                    sensorBanner(block, color: Theme.ember).padding(.top, 12)
                }

                setupViewport
                    .padding(.top, 18)

                startCTA
                    .padding(.top, 16)
            }

            // Leave a thin strip so Rally call peeks under the fold
            Spacer(minLength: 6)
                .frame(maxHeight: 6)
        }
        .padding(.horizontal, 22)
        .frame(minHeight: height, alignment: .top)
    }

    private var brandMark: some View {
        RallyBrandMark(height: 28)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var hero: some View {
        ViewThatFits(in: .vertical) {
            taglineHero(fontSize: preferredHeroSize)
            taglineHero(fontSize: compactHeroSize)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            ([homeTagline.lines.joined(separator: " ")] + [homeTagline.attribution].compactMap { $0 })
                .joined(separator: ", ")
        )
    }

    private func taglineHero(fontSize: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(homeTagline.lines.enumerated()), id: \.offset) { index, line in
                Text(line)
                    .foregroundStyle(index == homeTagline.lines.count - 1 ? Theme.ember : Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.68)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let attribution = homeTagline.attribution {
                Text("— \(attribution)")
                    .font(Theme.label(fontSize <= 34 ? 10 : 11, .bold))
                    .tracking(1.2)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.top, 10)
            }
        }
        .font(Theme.display(fontSize))
        .tracking(0.45)
        .lineSpacing(fontSize <= 34 ? -4 : -6)
        .shadow(color: Theme.blueHour.opacity(0.45), radius: 22, y: 0)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var preferredHeroSize: CGFloat {
        switch homeTagline.lines.count {
        case 1...2: 44
        case 3: 40
        default: 34
        }
    }

    private var compactHeroSize: CGFloat {
        switch homeTagline.lines.count {
        case 1...2: 38
        case 3: 34
        default: 29
        }
    }

    private func refreshTagline(now: Date = Date()) {
        let next = HomeTaglineRotation.current(now: now)
        guard next != homeTagline else { return }
        withAnimation(.easeInOut(duration: 0.35)) { homeTagline = next }
    }

    private var metaLine: some View {
        Text(metaCopy)
            .font(Theme.body(13))
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var metaCopy: String {
        let time = Date.now.formatted(date: .omitted, time: .shortened)
        return "\(time) · Dawn loop · phone GPS, cadence, earbuds in."
    }

    /// Bigger glass card: distance + vertical +/−, then In your ear row.
    private var setupViewport: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("DISTANCE")
                        .font(Theme.label(10))
                        .tracking(1.6)
                        .foregroundStyle(Theme.textSecondary)
                    Text(distanceLabel)
                        .font(Theme.display(36))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                        .minimumScaleFactor(0.8)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                VerticalGoalStepper(
                    canDecrease: currentGoalMeters > RunDistanceStepper.minimumMeters(for: model.distanceUnit),
                    onMinus: { adjustDistance(by: -0.5) },
                    onPlus: { adjustDistance(by: 0.5) }
                )
            }

            Button {
                Haptics.tap()
                scrollTarget = "coaches"
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("IN YOUR EAR")
                            .font(Theme.label(10))
                            .tracking(1.6)
                            .foregroundStyle(Theme.textSecondary)
                        Text(model.persona.name)
                            .font(Theme.body(16, .semibold))
                            .foregroundStyle(Theme.textPrimary)
                    }
                    Spacer()
                        Text("CHANGE ▾")
                        .font(Theme.label(11, .bold))
                        .tracking(1)
                        .foregroundStyle(Theme.textSecondary)
                }
                .padding(.top, 14)
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(Theme.hairline)
                        .frame(height: 1)
                }
                .padding(.top, 14)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("In your ear, \(model.persona.name). Change coach.")
            .accessibilityHint("Scrolls to coach list")
            .opacity(dayCoachPending && dayCoachStep == 1 ? 0 : 1)
            .allowsHitTesting(!(dayCoachPending && dayCoachStep == 1))
            .runCoachAnchor(.coach)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .rallyRowFill(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var startCTA: some View {
        Button("Let's R·ALLY") {
            Haptics.heavy()
            Task { await authorizeAndStart() }
        }
        .buttonStyle(RallyButtonStyle())
        .accessibilityHint(appleWatch.isEnabled ? "Starts the run on Apple Watch" : "Starts the run with phone sensors")
        .opacity(dayCoachPending && dayCoachStep == 0 ? 0 : 1)
        .allowsHitTesting(!(dayCoachPending && dayCoachStep == 0))
        .runCoachAnchor(.start)
    }

    private func authorizeAndStart() async {
        do {
            _ = try await access.authorizeRun()
            if appleWatch.isEnabled {
                appleWatch.refresh()
                if appleWatch.isInstalled {
                    startWithAppleWatch()
                } else {
                    await access.cancelAuthorizedRun()
                    showAppleWatchSetup = true
                }
            } else {
                model.startWorkout()
            }
        } catch AccessError.freeRunsExhausted {
            model.route = .paywall
        } catch {
            startError = error.localizedDescription
        }
    }

    private func startWithAppleWatch() {
        appleWatch.resetWorkoutState()
        showAppleWatchStart = true
        Task {
            let started = await appleWatch.startWorkout()
            guard started else {
                await access.cancelAuthorizedRun()
                return
            }
            Haptics.success()
            try? await Task.sleep(for: .milliseconds(700))
            showAppleWatchStart = false
            model.startWorkout()
        }
    }

    // MARK: - Distance

    private func adjustDistance(by deltaUnits: Double) {
        model.goal = .distance(meters: RunDistanceStepper.nextMeters(
            current: currentGoalMeters,
            deltaUnits: deltaUnits,
            unit: model.distanceUnit
        ))
    }

    private var currentGoalMeters: Double {
        if case .distance(let m) = model.goal { return m }
        switch model.activity {
        case .cycling: return 20_000
        case .rowing: return 2_000
        default: return 5_000
        }
    }

    private var distanceLabel: String {
        switch model.distanceUnit {
        case .kilometre:
            return String(format: "%.1f KM", currentGoalMeters / 1000)
        case .mile:
            return String(format: "%.1f MI", currentGoalMeters / 1609.344)
        }
    }

    // MARK: - Banners / last

    func sensorBanner(_ text: String, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "heart.fill")
                .foregroundStyle(color)
            Text(text)
                .font(Theme.body(13, .medium))
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(color.opacity(0.25), lineWidth: 1)
        )
    }

    var llmBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform")
                .foregroundStyle(Theme.warn)
            Text("AI coaching is temporarily unavailable. Built-in lines are ready.")
                .font(Theme.body(13, .medium))
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.warn.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.warn.opacity(0.25), lineWidth: 1)
        )
    }

    func lastCard(_ last: WorkoutSessionRecord) -> some View {
        Button {
            Haptics.tap()
            model.route = .summary(last)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    SectionLabel(text: "Last session")
                    Text(last.activity.title.uppercased())
                        .font(Theme.headline(18))
                    Text("\(last.rallyCount) rallies · \(Formatters.clock(last.durationSec))")
                        .font(Theme.body(13))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textMuted)
            }
            .padding(18)
            .rallyRowFill(in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.textPrimary)
        .accessibilityLabel("Last fight, \(last.activity.title), \(last.rallyCount) rallies")
    }
}
private struct AppleWatchStartSheet: View {
    @StateObject private var appleWatch = AppleWatchConnectionManager.shared
    let retry: () -> Void
    let cancel: () -> Void

    var body: some View {
        ZStack {
            Atmosphere(intensity: 0.4)
            VStack(spacing: 18) {
                statusIcon
                VStack(spacing: 7) {
                    Text(title)
                        .font(Theme.headline(22, .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.center)
                    Text(message)
                        .font(Theme.body(13))
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if case .failed = appleWatch.workoutState {
                    VStack(spacing: 9) {
                        Button("Try Again", action: retry)
                            .buttonStyle(RallyButtonStyle())
                        Button("Cancel", action: cancel)
                            .font(Theme.label(13, .bold))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(26)
        }
        .presentationDetents([.height(300)])
        .interactiveDismissDisabled(appleWatch.workoutState == .starting)
    }

    @ViewBuilder
    private var statusIcon: some View {
        ZStack {
            Circle()
                .fill(iconColor.opacity(0.13))
                .frame(width: 64, height: 64)
            if appleWatch.workoutState == .starting || appleWatch.workoutState == .idle {
                ProgressView().tint(Theme.ember).scaleEffect(1.15)
            } else {
                Image(systemName: iconName)
                    .font(.system(size: 25, weight: .bold))
                    .foregroundStyle(iconColor)
            }
        }
    }

    private var title: String {
        switch appleWatch.workoutState {
        case .idle, .starting: "Starting on Apple Watch…"
        case .live: "Apple Watch Live"
        case .failed: "Couldn’t start Apple Watch"
        }
    }

    private var message: String {
        switch appleWatch.workoutState {
        case .idle, .starting: "Keep your Watch unlocked and nearby."
        case .live: "R·ALLY is using your Watch for workout measurements."
        case .failed: "Make sure your Watch is unlocked, being worn and near your iPhone, then try again."
        }
    }

    private var iconName: String {
        switch appleWatch.workoutState {
        case .live: "checkmark"
        case .failed: "exclamationmark"
        default: "applewatch"
        }
    }

    private var iconColor: Color {
        switch appleWatch.workoutState {
        case .live: Theme.pulse
        case .failed: Theme.ember
        default: Theme.ember
        }
    }
}

enum RunDistanceStepper {
    static func unitMeters(for unit: DistanceUnit) -> Double {
        unit == .mile ? 1_609.344 : 1_000
    }

    static func minimumMeters(for unit: DistanceUnit) -> Double {
        0.5 * unitMeters(for: unit)
    }

    static func nextMeters(current: Double, deltaUnits: Double, unit: DistanceUnit) -> Double {
        max(minimumMeters(for: unit), current + deltaUnits * unitMeters(for: unit))
    }
}
