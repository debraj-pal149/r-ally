import Foundation
import Mixpanel

/// One Mixpanel client. Debug and Release each carry a single project token from the build.
///
/// Product analytics are always on when a token is configured. There is no in-app opt-out.
/// Guest installs identify with a local anonymous UUID. On Firebase sign-in we identify
/// with the account uid; on sign-out / delete we reset back to anonymous.
/// `device_paired` is intentionally not sent until wearable pairing works.
@MainActor
enum RallyAnalytics {
    private static var started = false
    private static var configured = false
    private static var hasSeenActiveScene = false
    private static var memory = AnalyticsMemory.new(now: Date())

    static func start() {
        guard !started else { return }
        guard !CostLabRuntime.enabled else { return }
        started = true
        // Older builds stored an opt-out preference. Clear it so past opt-outs do not stick.
        UserDefaults.standard.removeObject(forKey: AccountKeys.analyticsOptOut)
        memory = AnalyticsStore.load()
        AnalyticsStore.save(memory)
        bootstrapMixpanel()
    }

    private static func bootstrapMixpanel() {
        let token = bundleToken()
        guard !token.isEmpty else { return }
        let instance = Mixpanel.initialize(token: token, trackAutomaticEvents: false)
        instance.serverURL = apiHost
        instance.loggingEnabled = false
        instance.optInTracking()
        let accountId = UserDefaults.standard.string(forKey: AccountKeys.ownerUid)
        instance.identify(distinctId: accountId ?? memory.anonymousId)
        instance.registerSuperProperties([
            "app_version": appVersion,
            "build_type": buildType,
            "event_source": "ios_app",
            "environment": environment,
            "auth_state": accountId == nil ? "local" : "account",
        ])
        configured = true
        track("app_cold_launch")
    }

    static func identifyAccount(uid: String?) {
        guard configured, let uid, !uid.isEmpty else { return }
        let instance = Mixpanel.mainInstance()
        instance.identify(distinctId: uid)
        instance.registerSuperProperties(["auth_state": "account"])
        setPeople(["auth_uid": uid])
        flush()
    }

    static func resetIdentity() {
        guard configured else { return }
        let instance = Mixpanel.mainInstance()
        instance.reset()
        instance.identify(distinctId: memory.anonymousId)
        instance.registerSuperProperties([
            "app_version": appVersion,
            "build_type": buildType,
            "event_source": "ios_app",
            "environment": environment,
            "auth_state": "local",
        ])
        flush()
    }

    static func sync(persona: String, runnerLevel: String, hasWeight: Bool, stravaConnected: Bool) {
        var props: [String: MixpanelType] = [
            "onboarding_completed": memory.onboardingCompleted,
            "activated": memory.activated,
            "finished_workout_count": memory.finishedWorkoutCount,
            "persona": persona,
            "runner_level": runnerLevel,
            "has_weight": hasWeight,
            "strava_connected": stravaConnected,
        ]
        if let healthGranted = memory.healthGranted {
            props["health_authorized"] = healthGranted
        }
        if let lastWorkoutAt = memory.lastWorkoutAt {
            props["last_workout_at"] = lastWorkoutAt
        }
        if let lastQualifyingWorkoutAt = memory.lastQualifyingWorkoutAt {
            props["last_qualifying_workout_at"] = lastQualifyingWorkoutAt
        }
        setPeople(props)
    }

    static func onboardingCompleted(persona: String, hasName: Bool, hasWeight: Bool) {
        memory.onboardingCompleted = true
        let fire = memory.noteReadyForActivation()
        AnalyticsStore.save(memory)
        track("onboarding_completed", [
            "persona": persona,
            "has_name": hasName,
            "has_weight": hasWeight,
        ])
        setPeople([
            "onboarding_completed": true,
            "persona": persona,
            "has_weight": hasWeight,
        ])
        if fire { emitActivated() }
    }

    static func workoutStarted(persona: String, goalMeters: Double, runnerLevel: String, unit: String) {
        memory.workoutStarted = true
        let fire = memory.noteReadyForActivation()
        AnalyticsStore.save(memory)
        track("workout_started", [
            "persona": persona,
            "goal_m": goalMeters,
            "runner_level": runnerLevel,
            "unit": unit,
        ])
        setPeople([
            "persona": persona,
            "runner_level": runnerLevel,
        ])
        if fire { emitActivated() }
    }

    static func workoutFinished(
        activeSec: TimeInterval,
        distanceM: Double,
        paceSecPerKm: Double,
        kcal: Double,
        rallyCount: Int,
        persona: String,
        pbCount: Int,
        hadGPS: Bool,
        finishedAfterCritical: Bool
    ) {
        let now = Date()
        memory.workoutFinished = true
        memory.finishedWorkoutCount += 1
        memory.lastWorkoutAt = now
        if AnalyticsMemory.isQualifyingWorkout(activeSeconds: activeSec) {
            memory.lastQualifyingWorkoutAt = now
        }
        let fire = memory.noteReadyForActivation()
        AnalyticsStore.save(memory)
        track("workout_finished", [
            "active_sec": activeSec,
            "distance_m": distanceM,
            "pace_sec_per_km": paceSecPerKm,
            "kcal": kcal,
            "rally_count": rallyCount,
            "persona": persona,
            "pb_count": pbCount,
            "had_gps": hadGPS,
            "finished_after_critical": finishedAfterCritical,
        ])
        var people: [String: MixpanelType] = [
            "finished_workout_count": memory.finishedWorkoutCount,
            "last_workout_at": now,
            "persona": persona,
        ]
        if memory.lastQualifyingWorkoutAt == now {
            people["last_qualifying_workout_at"] = now
        }
        setPeople(people)
        flush()
        if fire { emitActivated() }
    }

    static func pauseChanged(paused: Bool) {
        track("workout_pause_changed", ["paused": paused])
    }

    static func muteChanged(muted: Bool) {
        track("coach_mute_changed", ["muted": muted])
    }

    static func personaChanged(persona: String, previous: String, source: String) {
        track("persona_changed", [
            "persona": persona,
            "previous": previous,
            "source": source,
        ])
        setPeople(["persona": persona])
    }

    static func shareCardReady(theme: String, format: String) {
        track("share_card_ready", [
            "theme": theme,
            "format": format,
        ])
    }

    static func coachReportReady(grade: String, source: String) {
        track("coach_report_ready", [
            "grade": grade,
            "source": source,
        ])
    }

    static func runCostSummary(_ summary: RunCostSummary) {
        track("run_cost_summary", summary.mixpanelProperties)
        flush()
    }

    /// Reports only structural guard metadata. The rejected payload and matched
    /// value are deliberately excluded from both Mixpanel and local diagnostics.
    static func privacyPayloadBlocked(_ record: PrivacyDiagnosticRecord) {
        trackPrivacyGuardEvent("privacy_payload_blocked", record: record)
    }

    static func privacyPayloadSanitized(_ record: PrivacyDiagnosticRecord) {
        trackPrivacyGuardEvent("privacy_payload_sanitized", record: record)
    }

    private static func trackPrivacyGuardEvent(_ name: String, record: PrivacyDiagnosticRecord) {
        track(name, [
            "diagnostic_id": record.id.uuidString,
            "provider_category": record.providerCategory,
            "request_type": record.requestType,
            "violation_type": record.violationType,
            "payload_field": record.payloadField,
            "sanitization_stage": record.sanitizationStage,
            "payload_sent": record.payloadSent,
            "guard_version": record.guardVersion,
            "prompt_schema_version": record.promptSchemaVersion,
            "length_bucket": record.lengthBucket,
        ])
        flush()
    }

    #if DEBUG
    /// A simulator-only end-to-end ingestion check. Product dashboards must
    /// exclude `diagnostic_event=true` as documented in the event catalogue.
    static func sendCostDiagnostic() {
        var summary = RunCostSummary(
            runID: UUID(), distanceM: 1_000, durationSeconds: 360, pricing: .current
        )
        summary.liveInput = 100
        summary.liveOutput = 20
        summary.liveRequests = 1
        summary.reportInput = 150
        summary.reportOutput = 75
        summary.reportRequests = 1
        summary.fishBytes = 80
        summary.fishRequests = 1
        var properties = summary.mixpanelProperties
        properties["diagnostic_event"] = true
        properties["diagnostic_name"] = "ios_simulator_completed_run_cost_v1"
        track("run_cost_summary", properties)
        flush()
    }
    #endif

    static func healthSaved(source: String) {
        track("health_saved", ["source": source])
    }

    static func healthPermission(granted: Bool) {
        let changed = memory.noteHealthPermission(granted: granted)
        AnalyticsStore.save(memory)
        guard changed else { return }
        track("health_permission_result", ["granted": granted])
        setPeople(["health_authorized": granted])
    }

    static func stravaConnect(ok: Bool) {
        track("strava_connect_result", ["ok": ok])
        if ok { setPeople(["strava_connected": true]) }
    }

    static func stravaDisconnected() {
        track("strava_disconnected")
        setPeople(["strava_connected": false])
    }

    static func stravaUpload(ok: Bool) {
        track("strava_upload_result", ["ok": ok])
    }

    static func noteWeight(hasWeight: Bool) {
        setPeople(["has_weight": hasWeight])
    }

    static func noteRunnerLevel(_ level: String) {
        setPeople(["runner_level": level])
    }

    static func appDidBecomeActive() {
        guard started else { return }
        guard hasSeenActiveScene else {
            hasSeenActiveScene = true
            return
        }
        track("app_foreground_return")
    }

    static func appDidEnterBackground() {
        guard started else { return }
        track("app_backgrounded")
        flush()
    }

    private static func emitActivated() {
        let days = AnalyticsMemory.daysSinceInstall(
            installAt: memory.installAt,
            now: Date(),
            calendar: .current
        )
        track("activated", ["days_since_install": days])
        setPeople(["activated": true])
        flush()
    }

    private static func track(_ name: String, _ properties: [String: MixpanelType] = [:]) {
        guard configured else { return }
        Mixpanel.mainInstance().track(event: name, properties: properties)
    }

    private static func setPeople(_ properties: [String: MixpanelType]) {
        guard configured else { return }
        Mixpanel.mainInstance().people.set(properties: properties)
    }

    private static func flush() {
        guard configured else { return }
        Mixpanel.mainInstance().flush()
    }

    private static func bundleToken() -> String {
        let raw = (Bundle.main.object(forInfoDictionaryKey: "MIXPANEL_TOKEN") as? String) ?? ""
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, !token.contains("$"), token.count >= 16 else { return "" }
        return token
    }

    private static var appVersion: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        return "\(short) (\(build))"
    }

    private static var buildType: String {
        #if DEBUG
        "debug"
        #else
        "release"
        #endif
    }

    private static var environment: String {
        #if DEBUG
        "development"
        #else
        "production"
        #endif
    }

    private static var apiHost: String {
        let configured = ((Bundle.main.object(forInfoDictionaryKey: "MIXPANEL_API_HOST") as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = ["https://api.mixpanel.com", "https://api-eu.mixpanel.com"]
        return allowed.contains(configured) ? configured : "https://api-eu.mixpanel.com"
    }
}

struct MLPricingCatalog: Codable, Sendable, Equatable {
    var version: String
    var effectiveAt: String
    var anthropicInputPerMillion: Double
    var anthropicOutputPerMillion: Double
    var fishPerMillionUTF8Bytes: Double
    var elevenLabsPerThousandCharacters: Double

    static let current = MLPricingCatalog(
        version: "2026-11-27-v1",
        effectiveAt: "2026-11-27T00:00:00Z",
        anthropicInputPerMillion: 0.10,
        anthropicOutputPerMillion: 0.50,
        fishPerMillionUTF8Bytes: 15,
        elevenLabsPerThousandCharacters: 0.04
    )
}

enum CostFunction: String, Sendable { case liveCoach = "live_coach", postRunReport = "post_run_report" }

struct RunCostSummary: Codable, Sendable {
    var runID: UUID
    var distanceM: Double
    var durationSeconds: Double
    var pricing: MLPricingCatalog
    var liveInput = 0, liveOutput = 0, liveRequests = 0
    var liveCacheWrite = 0, liveCacheRead = 0
    var reportInput = 0, reportOutput = 0, reportRequests = 0
    var reportCacheWrite = 0, reportCacheRead = 0
    var liveTimeouts = 0, liveHTTPErrors = 0, liveMaxTokens = 0, liveParseFailures = 0
    var reportTimeouts = 0, reportHTTPErrors = 0, reportMaxTokens = 0, reportParseFailures = 0
    var fishBytes = 0, fishRequests = 0
    var fishPrefetchBytes = 0, fishPlayedBytes = 0
    var prefetchedClips = 0, startedClips = 0, completedClips = 0
    var playedSeconds = 0.0, startupMs = 0.0, maxStartupMs = 0.0
    var elevenCharacters = 0, elevenRequests = 0
    var memoryHits = 0, diskHits = 0, dedupJoins = 0, fallbacks = 0

    var liveCost: Double {
        Self.anthropicCost(
            totalInput: liveInput, cacheWrite: liveCacheWrite, cacheRead: liveCacheRead,
            output: liveOutput, pricing: pricing
        )
    }
    var reportCost: Double {
        Self.anthropicCost(
            totalInput: reportInput, cacheWrite: reportCacheWrite, cacheRead: reportCacheRead,
            output: reportOutput, pricing: pricing
        )
    }

    static func anthropicCost(
        totalInput: Int, cacheWrite: Int, cacheRead: Int, output: Int, pricing: MLPricingCatalog
    ) -> Double {
        let uncached = max(0, totalInput - cacheWrite - cacheRead)
        let billedInput = Double(uncached)
            + Double(cacheWrite) * AnthropicConfiguration.cacheWriteMultiplier
            + Double(cacheRead) * AnthropicConfiguration.cacheReadMultiplier
        return billedInput / 1_000_000 * pricing.anthropicInputPerMillion
            + Double(output) / 1_000_000 * pricing.anthropicOutputPerMillion
    }
    var fishCost: Double { Double(fishBytes) / 1_000_000 * pricing.fishPerMillionUTF8Bytes }
    var elevenCost: Double { Double(elevenCharacters) / 1_000 * pricing.elevenLabsPerThousandCharacters }
    var totalCost: Double { liveCost + reportCost + fishCost + elevenCost }

    var mixpanelProperties: [String: MixpanelType] {
        ["$insert_id": "run_cost_\(runID.uuidString)", "run_id": runID.uuidString,
         "distance_m": distanceM, "duration_seconds": durationSeconds,
         "pricing_version": pricing.version, "pricing_effective_at": pricing.effectiveAt, "currency": "USD",
         "anthropic_live_model": AnthropicConfiguration.modelID, "anthropic_live_input_tokens": liveInput, "anthropic_live_output_tokens": liveOutput, "anthropic_live_requests": liveRequests, "anthropic_live_cost_usd": liveCost,
         "anthropic_live_cache_write_tokens": liveCacheWrite, "anthropic_live_cache_read_tokens": liveCacheRead,
         "anthropic_live_timeout_count": liveTimeouts, "anthropic_live_http_error_count": liveHTTPErrors, "anthropic_live_max_tokens_count": liveMaxTokens, "anthropic_live_parse_failure_count": liveParseFailures,
         "anthropic_report_model": AnthropicConfiguration.modelID, "anthropic_report_input_tokens": reportInput, "anthropic_report_output_tokens": reportOutput, "anthropic_report_requests": reportRequests, "anthropic_report_cost_usd": reportCost,
         "anthropic_report_cache_write_tokens": reportCacheWrite, "anthropic_report_cache_read_tokens": reportCacheRead,
         "anthropic_report_timeout_count": reportTimeouts, "anthropic_report_http_error_count": reportHTTPErrors, "anthropic_report_max_tokens_count": reportMaxTokens, "anthropic_report_parse_failure_count": reportParseFailures,
         "fish_tts_model": "s2-pro", "fish_tts_utf8_bytes": fishBytes, "fish_tts_requests": fishRequests, "fish_tts_cost_usd": fishCost,
         "elevenlabs_tts_model": "eleven_turbo_v2_5", "elevenlabs_tts_characters": elevenCharacters, "elevenlabs_tts_requests": elevenRequests, "elevenlabs_tts_cost_usd": elevenCost,
         "tts_memory_cache_hits": memoryHits, "tts_disk_cache_hits": diskHits, "tts_dedup_joins": dedupJoins, "tts_fallback_count": fallbacks,
         "tts_prefetched_clips": prefetchedClips, "tts_prefetch_started": startedClips,
         "tts_prefetch_completed": completedClips, "tts_prefetch_played_seconds": playedSeconds,
         "tts_prefetch_startup_ms_total": startupMs, "tts_prefetch_startup_ms_max": maxStartupMs,
         "fish_prefetch_utf8_bytes": fishPrefetchBytes, "fish_prefetch_started_utf8_bytes": fishPlayedBytes,
         "fish_prefetch_unused_cost_usd": Double(fishPrefetchBytes - fishPlayedBytes) * pricing.fishPerMillionUTF8Bytes / 1_000_000,
         "llm_cost_usd": liveCost + reportCost, "tts_cost_usd": fishCost + elevenCost, "cost_total_usd": totalCost,
         "cost_per_km_usd": distanceM > 0 ? totalCost / (distanceM / 1_000) : 0]
    }
}

actor RunCostLedger {
    static let shared = RunCostLedger()
    private var current = RunCostSummary(runID: UUID(), distanceM: 0, durationSeconds: 0, pricing: .current)
    private var active = false
    private var pendingClips: [UUID: Int] = [:]
    private var playingClips: Set<UUID> = []

    func begin() {
        pendingClips.removeAll()
        playingClips.removeAll()
        current = RunCostSummary(runID: UUID(), distanceM: 0, durationSeconds: 0, pricing: .current)
        active = true
    }
    func anthropic(usage: AnthropicUsage, function: CostFunction) {
        anthropic(
            input: usage.totalInputTokens,
            output: usage.output_tokens,
            cacheWrite: usage.cacheWriteTokens,
            cacheRead: usage.cacheReadTokens,
            function: function
        )
    }
    func anthropic(input: Int, output: Int, cacheWrite: Int = 0, cacheRead: Int = 0, function: CostFunction) {
        guard active else { return }
        if function == .liveCoach {
            current.liveInput += input
            current.liveOutput += output
            current.liveCacheWrite += cacheWrite
            current.liveCacheRead += cacheRead
            current.liveRequests += 1
        } else {
            current.reportInput += input
            current.reportOutput += output
            current.reportCacheWrite += cacheWrite
            current.reportCacheRead += cacheRead
            current.reportRequests += 1
        }
    }
    func anthropicFailure(_ failure: AnthropicFailureClass, function: CostFunction) {
        guard active else { return }
        if function == .liveCoach {
            switch failure {
            case .timeout: current.liveTimeouts += 1
            case .httpError: current.liveHTTPErrors += 1
            case .maxTokens: current.liveMaxTokens += 1
            case .parseFailure: current.liveParseFailures += 1
            }
        } else {
            switch failure {
            case .timeout: current.reportTimeouts += 1
            case .httpError: current.reportHTTPErrors += 1
            case .maxTokens: current.reportMaxTokens += 1
            case .parseFailure: current.reportParseFailures += 1
            }
        }
    }
    func ttsNetwork(provider: CloudTTSProvider, text: String, prefetchID: UUID? = nil) {
        guard active else { return }
        if let id = prefetchID {
            let bytes = provider == .fishAudio ? text.utf8.count : 0
            pendingClips[id] = bytes
            current.prefetchedClips += 1
            current.fishPrefetchBytes += bytes
        }
        if provider == .fishAudio { current.fishBytes += text.utf8.count; current.fishRequests += 1 }
        if provider == .elevenLabs { current.elevenCharacters += text.count; current.elevenRequests += 1 }
    }
    func playbackStarted(_ id: UUID?, delay: Duration) {
        guard active, let id, let bytes = pendingClips.removeValue(forKey: id) else { return }
        playingClips.insert(id)
        current.startedClips += 1
        current.fishPlayedBytes += bytes
        let parts = delay.components
        let ms = Double(parts.seconds) * 1000 + Double(parts.attoseconds) / 1e15
        current.startupMs += ms
        current.maxStartupMs = max(current.maxStartupMs, ms)
    }

    func playbackEnded(_ id: UUID, seconds: Double, completed: Bool) {
        guard active, playingClips.remove(id) != nil else { return }
        current.playedSeconds += seconds
        if completed { current.completedClips += 1 }
    }

    func cacheHit(memory: Bool) {
        guard active else { return }
        if memory { current.memoryHits += 1 } else { current.diskHits += 1 }
    }
    func dedupJoin() { if active { current.dedupJoins += 1 } }
    func fallback() { if active { current.fallbacks += 1 } }
    func snapshot() -> RunCostSummary { current }
    func finalize(runID: UUID, distanceM: Double, duration: Double) -> RunCostSummary {
        current.runID = runID; current.distanceM = distanceM; current.durationSeconds = duration
        active = false
        return current
    }
}
