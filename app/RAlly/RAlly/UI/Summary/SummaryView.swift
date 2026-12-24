import SwiftUI
import SwiftData

struct SummaryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var ctx
    var record: WorkoutSessionRecord
    var liveRallies: [RallyMoment]
    @State private var selected: RallyMomentRecord?
    @State private var stravaMsg: String?
    @State private var didPersist = false
    @State private var access = AccessController.shared
    @State private var isFinalizingAccess = false

    var body: some View {
        ZStack {
            Atmosphere(intensity: 0.7)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    PosterText(text: "The story\nof the run", size: 42)

                    // Top Metrics Overview
                    HStack(spacing: 0) {
                        stat(record.activity.title, "ACTIVITY")
                        stat(Formatters.clock(record.durationSec), "TIME")
                        stat(Formatters.km(record.distanceM), "KM")
                        if let hr = record.avgHR { stat("\(Int(hr))", "HR") }
                        if record.activeEnergyKcal > 0 { stat("\(Int(record.activeEnergyKcal.rounded()))", "KCAL") }
                    }
                    .padding(.vertical, 8)

                    if record.finishedAfterCritical {
                        Text("You rallied \(record.rallyCount) times and finished.")
                            .font(Theme.headline(19, .bold))
                            .foregroundStyle(Theme.emberSoft)
                    }

                    // 1. Pace-Gradient Route Map
                    PaceGradientMapView(coordinates: record.routeCoordinates)
                        .frame(height: 220)

                    // 2. Personal Best Badges Unlocked in this Run
                    if !record.personalBests.isEmpty {
                        personalBestsBanner(record.personalBests)
                    }

                    // 3. Coach's Field Report & Social Share Card
                    VStack(alignment: .leading, spacing: 12) {
                        CoachReportShareCard(
                            record: record,
                            report: effectiveShareReport,
                            persona: record.sharePersona
                        )
                        CoachShareControls(
                            record: record,
                            report: effectiveShareReport,
                            persona: record.sharePersona
                        )
                    }

                    // 4. Split-by-Split 1K Lap Breakdown Table
                    LapSplitsTableView(splits: record.splits)

                    // 5. Heart Rate Zone (Z1-Z5) Distribution Chart
                    HRZoneChartView(zones: record.hrZones)

                    // 6. Rally Timeline
                    RallyTimeline(spark: record.outputSpark, rallies: record.rallies, selected: $selected)
                    if let s = selected {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("\(Formatters.clock(s.t)). YOU WERE FADING")
                                .font(Theme.label(12, .bold))
                                .tracking(1.5)
                                .foregroundStyle(Theme.textMuted)
                            Text(s.text.uppercased())
                                .font(Theme.display(26))
                            if !s.aftermath.isEmpty {
                                Text(s.aftermath).foregroundStyle(Theme.pulse)
                                    .font(Theme.body(14, .medium))
                            }
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .rallyRowFill(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .transition(.opacity)
                    }

                    // Health & Strava Export
                    HStack(spacing: 10) {
                        Button(model.healthSavedSessionId == record.id ? "Saved to Health" : "Save to Health") {
                            Haptics.tap()
                            Task { @MainActor in
                                await model.saveToHealthIfNeeded(session: record, source: "manual")
                            }
                        }
                        .buttonStyle(GhostButtonStyle())
                        .disabled(model.healthSavedSessionId == record.id)

                        if StravaClient.isConfigured {
                            Button("Upload to Strava") {
                                Haptics.tap()
                                Task {
                                    do {
                                        try await model.strava.upload(session: record)
                                        stravaMsg = "Uploaded"
                                        RallyAnalytics.stravaUpload(ok: true)
                                    } catch {
                                        stravaMsg = error.localizedDescription
                                        RallyAnalytics.stravaUpload(ok: false)
                                    }
                                }
                            }
                            .buttonStyle(GhostButtonStyle())
                        }
                    }
                    if let stravaMsg {
                        Text(stravaMsg).font(Theme.body(12)).foregroundStyle(Theme.textSecondary)
                    }
                }
                .padding(22)
                .padding(.bottom, 90)
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button("Done") {
                Haptics.success()
                persistSessionIfNeeded()
                let showPaywall = access.shouldPresentPaywallAfterSummary
                access.shouldPresentPaywallAfterSummary = false
                model.route = showPaywall ? .paywall : .home
            }
            .buttonStyle(RallyButtonStyle())
            .disabled(isFinalizingAccess)
            .padding(.horizontal, 22)
            .padding(.top, 10)
            .padding(.bottom, 6)
            .background(
                LinearGradient(colors: [Theme.bg.opacity(0), Theme.bg.opacity(0.92), Theme.bg], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea(edges: .bottom)
            )
        }
        .foregroundStyle(Theme.textPrimary)
        .navigationBarHidden(true)
        // Persist as soon as summary appears so a kill/background before Done
        // does not drop the run from Activity history.
        .onAppear {
            persistSessionIfNeeded()
            isFinalizingAccess = true
            Task {
                await access.completeRun(workoutID: record.id)
                isFinalizingAccess = false
            }
        }
        .onChange(of: model.latestReport?.headline) { _, _ in
            try? ctx.save()
        }
        .alert("One free run left", isPresented: Bindable(access).showNinthRunWarning) {
            Button("Got it", role: .cancel) {
                access.showNinthRunWarning = false
            }
        } message: {
            Text("Your next run is still free. After that, choose RALLY Evolve to keep running.")
        }
    }

    private func persistSessionIfNeeded() {
        guard !CostLabRuntime.enabled else { return }
        guard !didPersist else { return }
        didPersist = true
        record.updatedAt = Date()
        if let uid = AuthService.shared.current?.uid {
            record.ownerUid = uid
        }
        ctx.insert(record)
        try? ctx.save()
        SyncRecorder.workoutUpserted(id: record.id, updatedAt: record.updatedAt)
    }

    /// Never leak the most recently generated report onto a different historical run.
    private var effectiveShareReport: CoachFieldReport {
        if model.lastRecord?.id == record.id, let latest = model.latestReport {
            return latest
        }
        return record.shareReport
    }

    private func personalBestsBanner(_ badges: [PersonalBestAchievement]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "trophy.fill")
                    .foregroundColor(Theme.accent)
                Text("NEW LIFETIME RECORDS SET")
                    .font(Theme.font(size: 10, weight: .black))
                    .tracking(1.2)
                    .foregroundColor(Theme.accent)
            }
            ForEach(badges) { pb in
                HStack {
                    Text(pb.title)
                        .font(Theme.font(size: 13, weight: .bold))
                        .foregroundStyle(Theme.onAccent)
                    Spacer()
                    Text(pb.formattedValue)
                        .font(Theme.font(size: 13, weight: .black))
                        .foregroundColor(Theme.accent)
                }
            }
        }
        .padding(14)
        .rallyRowFill(in: RoundedRectangle(cornerRadius: 14, style: .continuous), accent: Theme.accent)
    }

    func stat(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(l)
                .font(Theme.label(10, .semibold))
                .tracking(1.4)
                .foregroundStyle(Theme.textMuted)
            Text(v.uppercased())
                .font(Theme.numeric(18, .bold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(l) \(v)")
    }
}
