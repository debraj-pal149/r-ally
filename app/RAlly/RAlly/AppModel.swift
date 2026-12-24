import Foundation
import SwiftUI
import SwiftData
#if os(iOS)
import UIKit
import CoreLocation
import CoreMotion
#endif

enum AppRoute: Equatable {
    case welcome
    case onboarding
    case accessLoading
    case paywall
    case home
    case live
    case summary(WorkoutSessionRecord)
    case history
    case settings
}

enum CostLabRuntime {
    static var enabled: Bool {
        #if DEBUG && targetEnvironment(simulator)
        ProcessInfo.processInfo.arguments.contains("--cost-lab")
        #else
        false
        #endif
    }
}

enum RunSetupPreferences {
    static let goalMetersKey = "run.setup.goalMeters"
    static let selectedPromptKey = "run.setup.selectedPrompt"
    static let customPromptsKey = "run.setup.customPrompts"
    static let personaKey = "athlete.persona"

    static func loadGoal(defaults: UserDefaults = .standard) -> WorkoutGoal {
        let meters = defaults.double(forKey: goalMetersKey)
        return .distance(meters: meters >= 500 ? meters : 5_000)
    }

    static func saveGoal(_ goal: WorkoutGoal, defaults: UserDefaults = .standard) {
        guard case .distance(let meters) = goal, meters >= 500 else { return }
        defaults.set(meters, forKey: goalMetersKey)
    }

    static func loadSelectedPrompt(defaults: UserDefaults = .standard) -> String? {
        guard let value = defaults.string(forKey: selectedPromptKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else { return nil }
        let sanitized = OutboundPrivacyGuard.sanitizeCustomIntent(value)
        if sanitized != value { defaults.set(sanitized, forKey: selectedPromptKey) }
        return sanitized.isEmpty ? nil : sanitized
    }

    static func saveSelectedPrompt(_ prompt: String?, defaults: UserDefaults = .standard) {
        guard let value = prompt?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else {
            defaults.removeObject(forKey: selectedPromptKey)
            return
        }
        defaults.set(value, forKey: selectedPromptKey)
    }

    static func loadCustomPrompts(defaults: UserDefaults = .standard) -> [String] {
        let original = defaults.stringArray(forKey: customPromptsKey) ?? []
        let sanitized = original
            .map(OutboundPrivacyGuard.sanitizeCustomIntent)
            .filter { !$0.isEmpty }
            .uniqued()
        if sanitized != original { defaults.set(sanitized, forKey: customPromptsKey) }
        return sanitized
    }

    static func saveCustomPrompts(_ prompts: [String], defaults: UserDefaults = .standard) {
        defaults.set(prompts.uniqued(), forKey: customPromptsKey)
    }

    static func loadPersona(defaults: UserDefaults = .standard) -> Persona {
        guard let raw = defaults.string(forKey: personaKey),
              let id = Persona.ID(rawValue: raw) else { return Persona.named(.sarge) }
        return Persona.named(id)
    }

    static func savePersona(_ persona: Persona, defaults: UserDefaults = .standard) {
        defaults.set(persona.id.rawValue, forKey: personaKey)
    }
}

private extension Array where Element == String {
    func uniqued() -> [String] {
        var seen = Set<String>()
        return filter { seen.insert($0).inserted }
    }
}

@Observable
@MainActor
final class AppModel {
    var name: String = UserDefaults.standard.string(forKey: "athlete.name") ?? ""
    var age: Int = UserDefaults.standard.object(forKey: "athlete.age") as? Int ?? 32
    /// Body mass in kilograms for calorie estimates. Nil → `EngineConstants.defaultBodyWeightKg` (70). Device kcal still wins.
    var bodyWeightKg: Double? = UserDefaults.standard.object(forKey: "athlete.weightKg") as? Double {
        didSet {
            if let bodyWeightKg {
                UserDefaults.standard.set(bodyWeightKg, forKey: "athlete.weightKg")
            } else {
                UserDefaults.standard.removeObject(forKey: "athlete.weightKg")
            }
            RallyAnalytics.noteWeight(hasWeight: bodyWeightKg != nil)
        }
    }
    var hrMaxOverride: Double? = UserDefaults.standard.object(forKey: "athlete.hrMax") as? Double
    var thresholdPace: Double = UserDefaults.standard.object(forKey: "athlete.pace") as? Double ?? 330
    var persona: Persona = RunSetupPreferences.loadPersona() {
        didSet {
            if let savedLevel = UserDefaults.standard.string(forKey: "athlete.runnerLevel"),
           let level = RunnerLevel(rawValue: savedLevel) {
            runnerLevel = level
        }
            speech.voiceId = persona.voiceId
            if !CostLabRuntime.enabled {
                RunSetupPreferences.savePersona(persona)
                UserDefaults.standard.set(persona.voiceId, forKey: "coach.voiceId")
            }
        }
    }
    var activity: ActivityKind = .running
    var goal: WorkoutGoal = RunSetupPreferences.loadGoal() {
        didSet { if !CostLabRuntime.enabled { RunSetupPreferences.saveGoal(goal) } }
    }
    var selectedPrompt: String? = RunSetupPreferences.loadSelectedPrompt() {
        didSet { if !CostLabRuntime.enabled { RunSetupPreferences.saveSelectedPrompt(selectedPrompt) } }
    }
    var customPrompt: String = ""
    var customPrompts: [String] = RunSetupPreferences.loadCustomPrompts()
    var sourceKind: DataSourceKind = {
        // Physical iPhone from Xcode is almost always DEBUG. Never default that to Simulator.
        #if targetEnvironment(simulator)
        .simulator
        #else
        if let raw = UserDefaults.standard.string(forKey: "source.kind"),
           let kind = DataSourceKind(rawValue: raw) {
            return kind
        }
        return .device
        #endif
    }()
    var simulatorURLString: String = UserDefaults.standard.string(forKey: "sim.url") ?? "ws://127.0.0.1:7777/stream"
    var sessionCap: Int = UserDefaults.standard.object(forKey: "rally.cap") as? Int ?? 10
    var didOnboard: Bool = UserDefaults.standard.bool(forKey: "didOnboard")
    var route: AppRoute
    var selectedTab: MainTab = .run
    /// One-shot scroll target for Home (used by post-setup RunCoach tips).
    var pendingHomeScroll: String?
    var muted = false
    var spokenLine: String?
    var connectedToSim = false
    var llmOffline = false
    var bleEnabled = false
    var bleDevices: [(id: UUID, name: String)] = []
    var healthAuthorized = false
    var nrcWorkoutCount = 0
    var voiceId: String = UserDefaults.standard.string(forKey: "coach.voiceId") ?? CoachVoiceOption.defaultVoiceId {
        didSet {
            speech.voiceId = voiceId
            UserDefaults.standard.set(voiceId, forKey: "coach.voiceId")
        }
    }
    var voiceEngine: VoiceEngine = .cloud

    var liveT: TimeInterval = 0
    var liveRisk: Double = 0
    var liveState: EngineState = .cruising
    var liveLocomotion: Locomotion = .moving
    var liveLatest: [MetricKind: Double] = [:]
    var liveRallies: [RallyMoment] = []
    var livePaused = false
    var liveDisconnected = false
    var liveStartedAt: Date?
    var finishedAfterCritical = false
    var lastRecord: WorkoutSessionRecord?

    var runnerLevel: RunnerLevel = .intermediate {
        didSet {
            UserDefaults.standard.set(runnerLevel.rawValue, forKey: "athlete.runnerLevel")
            RallyAnalytics.noteRunnerLevel(runnerLevel.rawValue)
        }
    }

    var coachLevel: CoachLevel = CoachLevel.load() {
        didSet {
            guard coachLevel != oldValue else { return }
            coachLevel.save()
            applyCoachLevel()
        }
    }

    let engine = QuitRiskEngine()
    let calorieEstimator = CalorieEstimator()
    let trendTracker = TelemetryTrendTracker()
    let splitEngine = PeriodicSplitEngine()
    var latestReport: CoachFieldReport?
    var athleteHistory: AthleteHistoryCard = AthleteHistoryBuilder.loadPersisted()
    var distanceUnit: DistanceUnit = DistanceUnit.detect()
    var appearanceMode: AppearanceMode = AppearanceMode.load() {
        didSet {
            guard appearanceMode != oldValue else { return }
            UserDefaults.standard.set(appearanceMode.rawValue, forKey: AppearanceMode.defaultsKey)
            AppearanceMode.applyToWindows(appearanceMode)
            // Enqueue immediately so a cloud profile snapshot cannot snap appearance back.
            SyncRecorder.profileChanged()
        }
    }
    private var didFireOpeningPush = false
    private var lastHistoryCueKey: String? = nil
    private var engagementLineCount = 0
    let sources = DataSourceManager()
    let speech = SpeechEngine()
    let ble = BLEHeartRateDataSource()
    let universalBle = UniversalBLEDataSource()
    let appleWatch = WatchConnectivitySource()
    let health = HealthKitDataSource()
    let strava = StravaClient()
    let hkWriter = HealthKitWriter()
    let cache: LineCache

    private var lastTick: TimeInterval = -1
    private var lastSpokenTimestamp: TimeInterval = -10_000
    private var lastRiskReport: TimeInterval = -100
    private var lastRiskState: EngineState = .cruising
    private var recentLines: [String] = []
    private var simSource: SimulatorDataSource?
    private var deviceSource: DeviceSensorDataSource?
    private var activeClock = ActiveWorkoutClock()
    /// Guards against sim scenario-end + End button double-finishing one session.
    private var isEndingWorkout = false
    private var costLabCoachingEnabled = true
    private var lastCostLabUpdateT: TimeInterval = -1
    /// Running mean of HR samples this session (for summary avgHR).
    private var hrSum: Double = 0
    private var hrCount: Int = 0
    /// Prevents a second HealthKit workout write for the same finished session.
    private(set) var healthSavedSessionId: UUID?

    var hrMax: Double {
        hrMaxOverride ?? (211 - 0.64 * Double(age))
    }

    var greeting: String {
        let n = name.isEmpty ? "" : ", \(name)."
        return "\(Formatters.greeting())\(n)"
    }

    /// Cycling/rowing need effort sensors we do not ship in the phone-only product.
    var startBlockedReason: String? {
        if sourceKind == .simulator { return nil }
        if !activity.isShipped {
            return "v1 is running on phone sensors. Ride and row need a strap. Not this build."
        }
        return nil
    }

    /// Phone-only is the product. No scare banner.
    var phoneOnlyWarning: String? { nil }

    init() {
        let key = AnthropicClient.keyFromBundle()
        cache = LineCache(client: AnthropicClient(apiKey: key))
        llmOffline = key.trimmingCharacters(in: .whitespaces).isEmpty
        route = Self.initialRoute(
            didOnboard: UserDefaults.standard.bool(forKey: "didOnboard")
        )
        speech.voiceId = persona.voiceId
        voiceId = persona.voiceId
        if let savedLevel = UserDefaults.standard.string(forKey: "athlete.runnerLevel"),
           let level = RunnerLevel(rawValue: savedLevel) {
            runnerLevel = level
        }
        athleteHistory = AthleteHistoryBuilder.loadPersisted()
        distanceUnit = DistanceUnit.detect()
        applyCoachLevel()
        ble.onDevices = { [weak self] list in
            Task { @MainActor in
                self?.bleDevices = list.map { (id: $0.0, name: $0.1) }
            }
        }
    }

    /// Returning users wait for the server-authoritative allowance and
    /// subscription check before home or the paywall is shown.
    static func initialRoute(didOnboard: Bool) -> AppRoute {
        if didOnboard { return .accessLoading }
        if UserDefaults.standard.bool(forKey: AccountKeys.welcomeSeen) { return .onboarding }
        return .welcome
    }

    func markWelcomeSeen() {
        UserDefaults.standard.set(true, forKey: AccountKeys.welcomeSeen)
        route = .onboarding
    }

    func persistProfile(touchSync: Bool = true) {
        UserDefaults.standard.set(name, forKey: "athlete.name")
        UserDefaults.standard.set(age, forKey: "athlete.age")
        if let bodyWeightKg {
            UserDefaults.standard.set(bodyWeightKg, forKey: "athlete.weightKg")
        } else {
            UserDefaults.standard.removeObject(forKey: "athlete.weightKg")
        }
        UserDefaults.standard.set(thresholdPace, forKey: "athlete.pace")
        UserDefaults.standard.set(sessionCap, forKey: "rally.cap")
        UserDefaults.standard.set(simulatorURLString, forKey: "sim.url")
        UserDefaults.standard.set(sourceKind.rawValue, forKey: "source.kind")
        if let hrMaxOverride { UserDefaults.standard.set(hrMaxOverride, forKey: "athlete.hrMax") }
        UserDefaults.standard.set(voiceId, forKey: "coach.voiceId")
        UserDefaults.standard.set(appearanceMode.rawValue, forKey: AppearanceMode.defaultsKey)
        if touchSync {
            SyncRecorder.profileChanged()
        }
    }

    func completeOnboarding() {
        didOnboard = true
        UserDefaults.standard.set(true, forKey: "didOnboard")
        UserDefaults.standard.set(true, forKey: AccountKeys.welcomeSeen)
        RunCoach.markPending()
        #if !targetEnvironment(simulator)
        sourceKind = .device
        #endif
        persistProfile()
        RallyAnalytics.onboardingCompleted(
            persona: persona.id.rawValue,
            hasName: !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            hasWeight: bodyWeightKg != nil
        )
        Task { @MainActor in
            _ = await authorizeHealth()
        }
        route = .home
    }

    func authorizeHealth() async -> Bool {
        let granted = await health.requestAuthorization()
        healthAuthorized = granted
        RallyAnalytics.healthPermission(granted: granted)
        return granted
    }

    func applyCoachLevel() {
        engine.gapScale = coachLevel.gapScale
    }

    func selectPersona(_ next: Persona, source: String) {
        let previous = persona.id.rawValue
        guard persona.id != next.id else { return }
        persona = next
        // Protect the local choice from an older cloud profile snapshot on relaunch.
        SyncRecorder.profileChanged()
        RallyAnalytics.personaChanged(persona: next.id.rawValue, previous: previous, source: source)
    }

    func saveCustomPrompt(_ raw: String) {
        let prompt = OutboundPrivacyGuard.sanitizeCustomIntent(raw)
        guard !prompt.isEmpty else { return }
        if !customPrompts.contains(prompt) {
            customPrompts.append(prompt)
            RunSetupPreferences.saveCustomPrompts(customPrompts)
        }
        selectedPrompt = prompt
        customPrompt = ""
    }

    func deleteCustomPrompt(_ prompt: String) {
        customPrompts.removeAll { $0 == prompt }
        RunSetupPreferences.saveCustomPrompts(customPrompts)
        if selectedPrompt == prompt { selectedPrompt = nil }
    }

    /// Kick location/motion prompts before the first outdoor run.
    func prepareDevicePermissions() {
        #if os(iOS)
        let loc = CLLocationManager()
        loc.requestWhenInUseAuthorization()
        if CMPedometer.isCadenceAvailable() || CMPedometer.isDistanceAvailable() {
            let pedo = CMPedometer()
            pedo.startUpdates(from: Date()) { _, _ in }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { pedo.stopUpdates() }
        }
        #endif
    }

    func refreshHistory(from sessions: [WorkoutSessionRecord]) {
        athleteHistory = AthleteHistoryBuilder.build(from: sessions)
        distanceUnit = DistanceUnit.detect()
    }

    func startWorkout() {
        guard startBlockedReason == nil else { return }
        Task { await RunCostLedger.shared.begin() }
        // Physical phone product is Run. Never leave a leftover sim activity.
        #if !targetEnvironment(simulator)
        if sourceKind == .device { activity = .running }
        #endif
        if !activity.isShipped, sourceKind == .device { activity = .running }
        engine.reset(activity: activity, maxHR: hrMax, sessionCap: sessionCap)
        applyCoachLevel()
        calorieEstimator.reset()
        isEndingWorkout = false
        hrSum = 0
        hrCount = 0
        healthSavedSessionId = nil
        liveT = 0
        liveRisk = 0
        liveState = .cruising
        liveLocomotion = .moving
        liveLatest = [:]
        liveRallies = []
        livePaused = false
        liveDisconnected = false
        liveStartedAt = Date()
        activeClock.reset()
        lastTick = -1
        recentLines = []
        finishedAfterCritical = false
        spokenLine = nil
        speech.muted = muted
        trendTracker.reset()
        splitEngine.reset()
        latestReport = nil
        didFireOpeningPush = false
        lastHistoryCueKey = nil
        engagementLineCount = 0
        lastCostLabUpdateT = -1
        distanceUnit = DistanceUnit.detect()
        athleteHistory = CostLabRuntime.enabled ? AthleteHistoryCard() : AthleteHistoryBuilder.loadPersisted()
        LifetimePromptMemory.shared.beginRun()
        cache.resetForNewRun()
        trendTracker.previousWorkoutMaxDistanceM = max(athleteHistory.previousQuitDistanceM, athleteHistory.longestDistanceM)
        trendTracker.thirtyDayFastestPace = athleteHistory.thirtyDayBestPaceSecPerKm > 0
            ? athleteHistory.thirtyDayBestPaceSecPerKm
            : 300
        speech.warmSession()

        // Phone sensors are the primary path. Universal BLE (Polar, Wahoo, Stryd, WHOOP, Garmin)
        // automatically layers live HR, cadence, and power onto the run telemetry.
        var supplements: [SupplementalHRSource] = [universalBle]
        if AppleWatchConnectionManager.shared.isEnabled,
           AppleWatchConnectionManager.shared.isInstalled {
            supplements.append(appleWatch)
        }
        if sourceKind == .simulator {
            let url = URL(string: simulatorURLString) ?? URL(string: "ws://127.0.0.1:7777/stream")!
            let sim = SimulatorDataSource(url: url)
            sim.persona = persona.id.rawValue
            sim.onConnectionChange = { [weak self] ok in
                Task { @MainActor in
                    self?.connectedToSim = ok
                    self?.liveDisconnected = !ok
                    if !ok, let self, !self.livePaused {
                        self.livePaused = true
                        self.activeClock.setPaused(true)
                    }
                }
            }
            sim.onHello = { [weak self] _, act in
                Task { @MainActor in
                    guard let self else { return }
            // Lab / ride / row scenarios stay on Run. Phone product does not follow them.
                    if act.isShipped {
                        self.activity = act
                        self.engine.reset(activity: act, maxHR: self.hrMax, sessionCap: self.sessionCap)
                        self.applyCoachLevel()
                    }
                }
            }
            sim.onScenarioEnded = { [weak self] in
                Task { @MainActor in self?.endWorkout() }
            }
            if CostLabRuntime.enabled {
                sim.onRunConfig = { [weak self] config in
                    guard let self else { return }
                    if let id = Persona.ID(rawValue: config.persona) {
                        self.persona = Persona.named(id)
                        sim.persona = id.rawValue
                    }
                    self.costLabCoachingEnabled = config.coachingEnabled
                    self.selectedPrompt = config.prompt
                    self.goal = .distance(meters: config.goalMeters)
                }
            }
            simSource = sim
            deviceSource = nil
            sources.configure(primary: sim, supplements: [])
        } else {
            let dev = DeviceSensorDataSource()
            deviceSource = dev
            simSource = nil
            sources.configure(primary: dev, supplements: supplements)
            // Ask Health once so the finished run can save. Not used for live tracking.
            Task { @MainActor in
                if !self.healthAuthorized {
                    _ = await self.authorizeHealth()
                }
            }
        }
        sources.onSample = { [weak self] sample in
            self?.ingest(sample)
        }
        sources.start()
        let goalMeters: Double
        if case .distance(let meters) = goal {
            goalMeters = meters
        } else {
            goalMeters = 0
        }
        if !CostLabRuntime.enabled {
            RallyAnalytics.workoutStarted(
                persona: persona.id.rawValue,
                goalMeters: goalMeters,
                runnerLevel: runnerLevel.rawValue,
                unit: distanceUnit.rawValue
            )
        }
        route = .live
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = true
        #endif
    }

    func togglePause() {
        livePaused.toggle()
        activeClock.setPaused(livePaused)
        RallyAnalytics.pauseChanged(paused: livePaused)
        // Stop GPS/pedometer distance accrual while paused so resume does not jump.
        deviceSource?.setPaused(livePaused)
    }

    /// Mute means silence now — cut any line already playing, not only the next one.
    func setMuted(_ on: Bool) {
        let changed = muted != on
        muted = on
        speech.muted = on
        if changed { RallyAnalytics.muteChanged(muted: on) }
        if on {
            speech.silenceNow()
            spokenLine = nil
        }
    }

    func endWorkout() {
        guard !isEndingWorkout else { return }
        isEndingWorkout = true
        sources.stop()
        speech.stop()
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = false
        #endif
        let ended = Date()
        let started = liveStartedAt ?? ended
        let distance = liveLatest[.distanceM] ?? 0
        let duration = liveT
        let elevationGain = trendTracker.totalElevationGainM
        let elevationLoss = trendTracker.totalElevationLossM
        let movingSec = trendTracker.movingDurationSec
        let rawAvgPace = distance > 0 ? (duration / distance) * 1000 : 0
        let avgGrade = distance > 0 ? ((elevationGain - elevationLoss) / distance) * 100 : 0
        let gapAvgPace = GradeAdjustedCalculator.gradeAdjustedPace(rawPaceSecPerKm: rawAvgPace, gradePercent: avgGrade)
        let splits = trendTracker.lapSplits
        let hrZones = trendTracker.computeHRZones(maxHR: hrMax)
        let breadcrumbs = trendTracker.breadcrumbs

        let finalKcal = calorieEstimator.totalKcal
        let avgHR: Double? = hrCount > 0 ? hrSum / Double(hrCount) : liveLatest[.heartRateBpm]

        let unlockedPBs = CostLabRuntime.enabled ? [] : PersonalBestStore.shared.evaluateSession(
            distanceM: distance,
            durationSec: duration,
            elevationGainM: elevationGain,
            splits: splits
        )

        let rec = WorkoutSessionRecord(
            startedAt: started,
            endedAt: ended,
            activityRaw: activity.rawValue,
            durationSec: duration,
            distanceM: distance,
            avgHR: avgHR,
            rallyCount: liveRallies.count,
            outputSpark: engine.store.sparkline(),
            rallies: liveRallies.map { RallyMomentRecord(t: $0.t, kindRaw: $0.kind.rawValue, text: $0.text, aftermath: $0.aftermath) },
            personaRaw: persona.id.rawValue,
            finishedAfterCritical: finishedAfterCritical,
            elevationGainM: elevationGain,
            elevationLossM: elevationLoss,
            movingDurationSec: movingSec,
            gapAveragePaceSecPerKm: gapAvgPace,
            splits: splits,
            hrZones: hrZones,
            routeCoordinates: breadcrumbs,
            personalBests: unlockedPBs,
            activeEnergyKcal: finalKcal
        )
        lastRecord = rec
        if !CostLabRuntime.enabled {
            athleteHistory = AthleteHistoryBuilder.incorporateFinished(
                distanceM: distance,
                durationSec: duration,
                endedAt: ended,
                into: athleteHistory
            )
            RallyAnalytics.workoutFinished(
                activeSec: duration,
                distanceM: distance,
                paceSecPerKm: rawAvgPace,
                kcal: finalKcal,
                rallyCount: liveRallies.count,
                persona: persona.id.rawValue,
                pbCount: unlockedPBs.count,
                hadGPS: !breadcrumbs.isEmpty,
                finishedAfterCritical: finishedAfterCritical
            )
        }
        Task { @MainActor in
            if !CostLabRuntime.enabled {
                await self.saveToHealthIfNeeded(session: rec, source: "auto")
            }
            let generated = await CoachReportGenerator.shared.generateReport(
                record: rec,
                persona: persona,
                runnerLevel: runnerLevel,
                client: AnthropicClient(apiKey: AnthropicClient.keyFromBundle())
            )
            let report = generated.report
            if let usage = generated.usage {
                await RunCostLedger.shared.anthropic(usage: usage, function: .postRunReport)
            }
            if let failure = generated.failureClass {
                await RunCostLedger.shared.anthropicFailure(failure, function: .postRunReport)
            }
            self.latestReport = report
            // Keep Activity detail / SwiftData copy in sync with the report.
            rec.reportHeadline = report.headline
            rec.reportDebrief = report.debrief
            rec.reportQuote = report.coachQuote
            rec.reportGrade = report.athleteGrade
            if !CostLabRuntime.enabled {
                RallyAnalytics.coachReportReady(grade: report.athleteGrade, source: generated.source)
            }
            let costSummary = await RunCostLedger.shared.finalize(
                runID: rec.id,
                distanceM: rec.distanceM,
                duration: rec.durationSec
            )
            if CostLabRuntime.enabled {
                await self.simSource?.postCostComplete(costSummary)
            } else {
                RallyAnalytics.runCostSummary(costSummary)
            }
        }
        route = .summary(rec)
    }

    /// Idempotent Health write for the finished session (auto + manual button).
    func saveToHealthIfNeeded(session: WorkoutSessionRecord, source: String) async {
        guard !CostLabRuntime.enabled else { return }
        guard healthSavedSessionId != session.id else { return }
        let saved = await hkWriter.save(session: session)
        guard saved else { return }
        healthSavedSessionId = session.id
        RallyAnalytics.healthSaved(source: source)
    }

    private func ingest(_ sample: MetricSample) {
        if livePaused { return }
        var activeSample = sample
        activeSample.timestamp = activeClock.activeTimestamp(for: sample.timestamp)
        engine.ingest(activeSample)
        if sample.kind == .activeEnergyKcal {
            // Keep the highest cumulative device total. A lower blip must not
            // replace the live number or the saved total.
            calorieEstimator.receiveDeviceSample(sample.value)
            liveLatest[.activeEnergyKcal] = calorieEstimator.totalKcal
        } else {
            liveLatest[sample.kind] = sample.value
        }
        if sample.kind == .heartRateBpm, sample.value > 0 {
            hrSum += sample.value
            hrCount += 1
        }
        let sec = floor(activeSample.timestamp)
        liveT = activeSample.timestamp
        if sec > lastTick {
            lastTick = sec
            tick(sec)
        }
    }

    private func tick(_ t: TimeInterval) {
        updateGoalProgress()
        if speech.callInterrupted, spokenLine != nil {
            withAnimation(.easeOut(duration: 0.15)) { spokenLine = nil }
        }
        let result = engine.tick(
            t: t,
            speechBusy: speech.speaking || speech.mustStaySilent || !coachLevel.coachingEnabled
        )
        liveRisk = result.risk
        liveState = result.state
        liveLocomotion = result.locomotion
        if result.state == .critical { finishedAfterCritical = true }

        let speed = liveLatest[.speedMps] ?? 0
        let hr = liveLatest[.heartRateBpm]
        let cadence = liveLatest[.cadenceSpm]
        let power = liveLatest[.powerWatts]
        let alt = liveLatest[.altitudeM]
        let grade = liveLatest[.gradePercent]
        let dist = liveLatest[.distanceM] ?? 0
        let lat = liveLatest[.latitude]
        let lon = liveLatest[.longitude]

        // Calorie estimation (or passthrough if device already owns the value).
        if !calorieEstimator.isDeviceOwned {
            calorieEstimator.tick(
                speedMps: speed,
                gradePercent: grade ?? 0,
                weightKg: bodyWeightKg
            )
            // Push estimate into liveLatest so MetricTiles picks it up.
            if calorieEstimator.totalKcal > 0 {
                liveLatest[.activeEnergyKcal] = calorieEstimator.totalKcal
            }
        }
        // If device owns, liveLatest[.activeEnergyKcal] was already set by ingest().

        trendTracker.recordPoint(
            t: t,
            speedMps: speed,
            hrBpm: hr,
            maxHR: hrMax,
            cadenceSpm: cadence,
            powerWatts: power,
            altitudeM: alt,
            gradePercent: grade,
            latitude: lat,
            longitude: lon,
            cumulativeDistanceM: dist
        )

        // Cost Lab is a DEBUG iPhone-Simulator-only flow. It reports live usage
        // to the local dashboard and can suppress every live coaching request.
        if CostLabRuntime.enabled {
            if t - lastRiskReport >= 5 || result.state != lastRiskState {
                simSource?.sendRisk(t: t, score: result.risk, state: result.state)
                lastRiskReport = t
                lastRiskState = result.state
            }
            if floor(t) > lastCostLabUpdateT {
                lastCostLabUpdateT = floor(t)
                let sim = simSource
                Task {
                    let summary = await RunCostLedger.shared.snapshot()
                    sim?.sendCostUpdate(summary)
                }
            }
            if !costLabCoachingEnabled { return }
        }

        // Evaluate closed-loop feedback from last intervention
        let currentPace = speed > 0.3 ? (1000.0 / speed) : 0
        if let evaluated = trendTracker.evaluatePendingInterventions(currentT: t, currentPace: currentPace) {
            if evaluated.result == .surged {
                // Positively reinforced
            }
        }

        // Periodic distance split callouts (km or mile by locale)
        if activity == .running,
           !speech.mustStaySilent,
           !speech.speaking,
           result.trigger == nil,
           let splitLine = splitEngine.checkKilometerSplit(
               currentDistanceM: dist,
               currentElapsedT: t,
               persona: persona,
               currentPaceSecPerKm: currentPace,
               unit: distanceUnit
           ) {
            fireDirectSplitLine(DistanceUnitNormalizer.normalize(splitLine, to: distanceUnit), t: t)
            return
        }

        // Off keeps the run clock and split callouts. Pep talks, tips, milestones,
        // history shouts, and live Claude stay quiet until the next unit.
        if !coachLevel.coachingEnabled { return }

        // First-minute history opening push (once). Window extends to 2 min so a slow
        // start / early stop doesn't permanently skip the initiation beat.
        if !didFireOpeningPush,
           activity == .running,
           t >= 8, t <= 120,
           !speech.mustStaySilent,
           !speech.speaking,
           result.trigger == nil,
           liveLocomotion != .stopped {
            didFireOpeningPush = true
            let opening = athleteHistory.openingPushLine(persona: persona, unit: distanceUnit)
            fireDirectSplitLine(opening, t: t)
            return
        }

        // Check for 34 milestone & telemetry states
        var targetDist: Double? = nil
        if case .distance(let m) = goal { targetDist = Double(m) }
        let milestone = trendTracker.evaluateMilestone(
            t: t,
            distanceM: dist,
            targetDistanceM: targetDist,
            speedMps: speed,
            hrBpm: hr,
            maxHR: hrMax,
            cadenceSpm: cadence,
            powerWatts: power,
            gradePercent: grade,
            engineState: result.state,
            locomotion: result.locomotion,
            lastSpokenT: lastSpokenTimestamp
        )

        let rawHistoryCue = athleteHistory.gatedCue(
            distanceM: dist,
            currentPaceSecPerKm: currentPace,
            milestone: milestone,
            engineState: result.state,
            elapsed: t
        )
        // Sticky until spoken: keep injecting a new cue until a line actually fires with it.
        let historyCue: String? = {
            guard let cue = rawHistoryCue, cue != lastHistoryCueKey else { return nil }
            return cue
        }()

        // Breakthrough history moments: shout immediately at the right time.
        if let cue = historyCue,
           athleteHistory.shouldSpeakDirectly(cue),
           !speech.mustStaySilent,
           !speech.speaking,
           result.trigger == nil,
           t - lastSpokenTimestamp >= 20 * coachLevel.gapScale {
            lastHistoryCueKey = cue
            let beat = athleteHistory.spokenBeat(for: cue, persona: persona, unit: distanceUnit)
            fireDirectSplitLine(beat, t: t)
            return
        }

        let ctx = lineContext(snapshot: result.snapshot, t: t, milestone: milestone, historyCue: historyCue)
        if !speech.mustStaySilent {
            cache.maybePrefetch(ctx: ctx, risk: result.risk)
        }
        llmOffline = cache.llmOffline

        if let sim = simSource {
            if t - lastRiskReport >= 5 || result.state != lastRiskState {
                sim.sendRisk(t: t, score: result.risk, state: result.state)
                lastRiskReport = t
                lastRiskState = result.state
            }
        }

        if let kind = result.trigger {
            guard !speech.mustStaySilent, !speech.speaking else { return }
            fire(kind: kind, t: t, ctx: ctx, output: result.channels.output)
        } else if milestone != nil, !speech.mustStaySilent, !speech.speaking, (t - lastSpokenTimestamp >= 45 * coachLevel.gapScale) {
            fire(kind: .milestone, t: t, ctx: ctx, output: result.channels.output)
        }
    }

    private func fire(kind: TriggerKind, t: TimeInterval, ctx: LineContext, output: Double) {
        lastSpokenTimestamp = t
        if let cue = ctx.historyCue {
            lastHistoryCueKey = cue
        }
        let start = Date()
        let popped = cache.pop(kind: kind, ctx: ctx)
        if kind == .engagement {
            engagementLineCount += 1
        }
        let spokenText = DistanceUnitNormalizer.normalize(popped.text, to: distanceUnit)
        let latency = Int(Date().timeIntervalSince(start) * 1000)
        noteSpoken(spokenText)
        withAnimation(.easeInOut(duration: 0.2)) {
            spokenLine = spokenText
        }
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        #endif

        speech.prefetch(spokenText)

        let lineID = spokenText
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(8.0))
            if self.spokenLine == lineID {
                withAnimation(.easeOut(duration: 0.3)) {
                    self.spokenLine = nil
                }
            }
        }

        let curSpeed = liveLatest[.speedMps] ?? 0
        let curPace = curSpeed > 0.3 ? (1000.0 / curSpeed) : 0
        trendTracker.recordIntervention(
            t: t,
            line: spokenText,
            trigger: kind,
            milestone: ctx.milestoneState,
            currentPace: curPace,
            cadence: liveLatest[.cadenceSpm],
            hr: liveLatest[.heartRateBpm]
        )

        speech.speak(spokenText, persona: persona) { [weak self] in
            guard let self else { return }
            self.engine.policy.noteSpeechEnded(t: self.liveT)
            self.simSource?.sendSpeechDone(t: self.liveT)
            guard !self.speech.mustStaySilent else { return }
            let nextKind: TriggerKind = self.liveLocomotion == .stopped ? .stillStopped : .keepGoing
            let peek = FallbackLines.line(kind: nextKind, ctx: ctx)
            self.speech.prefetch(peek)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2.0))
                if self.spokenLine == spokenText {
                    withAnimation(.easeOut(duration: 0.3)) {
                        self.spokenLine = nil
                    }
                }
            }
        }
        simSource?.sendTrigger(t: t, kind: kind, persona: persona.id.rawValue, text: spokenText, sourceLLM: popped.sourceLLM, latencyMs: latency)
        var moment = RallyMoment(t: t, kind: kind, text: spokenText, sourceLLM: popped.sourceLLM, latencyMs: latency, aftermath: "")
        moment.outputAtTrigger = output
        liveRallies.append(moment)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(40))
            await MainActor.run {
                guard let self else { return }
                if let later = self.engine.store.value(kind: MetricKind.speedMps, around: t, plus: 40) ?? self.engine.store.latest(MetricKind.speedMps),
                   let before = moment.outputAtTrigger, before > 0 {
                    let pct = Int(((later - before) / before) * 100)
                    let after = pct >= 0 ? "Pace recovered \(pct) % within 40 s" : "Still grinding."
                    if let idx = self.liveRallies.firstIndex(where: { $0.id == moment.id }) {
                        self.liveRallies[idx].aftermath = after
                    }
                }
            }
        }
    }

    private func fireDirectSplitLine(_ text: String, t: TimeInterval) {
        guard !speech.mustStaySilent else { return }
        let spokenText = DistanceUnitNormalizer.normalize(text, to: distanceUnit)
        lastSpokenTimestamp = t
        noteSpoken(spokenText)
        withAnimation(.easeInOut(duration: 0.2)) {
            spokenLine = spokenText
        }
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
        speech.prefetch(spokenText)
        speech.speak(spokenText, persona: persona) { [weak self] in
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2.0))
                if self?.spokenLine == spokenText {
                    withAnimation(.easeOut(duration: 0.3)) {
                        self?.spokenLine = nil
                    }
                }
            }
        }
    }

    /// Track spoken text for in-run avoid + lifetime fingerprint memory.
    private func noteSpoken(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        recentLines.removeAll { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        recentLines.append(trimmed)
        if recentLines.count > 12 {
            recentLines.removeFirst(recentLines.count - 12)
        }
        LifetimePromptMemory.shared.recordSpokenLine(trimmed)
    }

    private func updateGoalProgress() {
        let progress: Double = {
            switch goal {
            case .distance(let m): return m > 0 ? (liveLatest[.distanceM] ?? 0) / m : 0
            case .duration(let s): return s > 0 ? liveT / s : 0
            case .rounds, .sets: return 0
            }
        }()
        engine.setGoalProgress(progress)
    }

    private func lineContext(snapshot: String, t: TimeInterval, milestone: MilestoneState? = nil, historyCue: String? = nil) -> LineContext {
        let slope = trendTracker.paceSlope(windowSec: 60)
        let slopeDesc: String = {
            if slope < -8 { return "surging and accelerating faster" }
            if slope > 10 { return "fading and slowing down" }
            return "holding steady pace"
        }()

        return LineContext(
            activity: activity,
            elapsed: t,
            distanceM: liveLatest[.distanceM] ?? 0,
            goal: goal,
            snapshot: snapshot,
            prompt: selectedPrompt,
            intensityMaximum: engine.policy.intensityMaximum,
            recent: recentLines,
            persona: persona,
            progressLabel: progressLabel(),
            runnerLevel: runnerLevel,
            paceSlopeDescription: slopeDesc,
            milestoneState: milestone,
            closedLoopFeedback: trendTracker.lastClosedLoopDescription,
            distanceUnit: distanceUnit,
            athleteHistoryLines: athleteHistory.leanPromptLines,
            historyCue: historyCue,
            engagementSequence: engagementLineCount
        )
    }

    func progressLabel() -> String {
        switch goal {
        case .distance(let m):
            let d = liveLatest[.distanceM] ?? 0
            let pct = m > 0 ? Int((d / m) * 100) : 0
            return "\(Formatters.km(d)) km of \(Formatters.km(m)) km goal (\(pct)%)"
        case .duration(let s):
            return "\(Formatters.clock(liveT)) of \(Formatters.clock(s))"
        case .rounds(let n):
            return "boxing · \(n) rounds"
        case .sets(let n):
            return "\(Int(liveLatest[.repCount] ?? 0)) reps · \(n) sets"
        }
    }

    func metricDisplay(_ kind: MetricKind) -> String {
        guard let v = liveLatest[kind] else { return "-" }
        switch kind {
        case .paceSecPerKm:
            if liveLocomotion == .stopped || (liveLatest[.speedMps] ?? 0) < EngineConstants.vStop {
                return "-"
            }
            return Formatters.pace(v)
        case .distanceM: return Formatters.distance(v, unit: distanceUnit)
        case .cadenceSpm:
            // 0 means "no steps right now", not a real cadence reading.
            return v > 0 ? String(Int(v.rounded())) : "-"
        case .heartRateBpm, .strokeRateSpm, .punchRatePpm, .powerWatts, .repCount:
            return String(Int(v.rounded()))
        case .repVelocityMps, .speedMps, .motionIntensityG, .gradePercent:
            return String(format: "%.2f", v)
        case .activeEnergyKcal, .altitudeM:
            return String(Int(v.rounded()))
        case .motionStationary:
            return v >= 0.5 ? "still" : "move"
        case .latitude, .longitude:
            return String(format: "%.5f", v)
        }
    }
}
