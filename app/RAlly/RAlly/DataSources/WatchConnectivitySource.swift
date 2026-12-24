import Combine
import Foundation
import HealthKit
import WatchConnectivity

enum AppleWatchAvailability: Equatable {
    case checking
    case noPairedWatch
    case installRequired
    case ready
    case unavailable
}

enum AppleWatchWorkoutState: Equatable {
    case idle
    case starting
    case live
    case failed(String)
}

private struct AppleWatchPayload: Sendable {
    var workoutState: String?
    var message: String?
    var metric: String?
    var value: Double?
    var elapsed: Double?

    init(_ dictionary: [String: Any]) {
        workoutState = dictionary["workoutState"] as? String
        message = dictionary["message"] as? String
        metric = dictionary["metric"] as? String
        value = dictionary["value"] as? Double
        elapsed = dictionary["elapsed"] as? Double
    }
}

/// Owns the iPhone side of the Rally watch companion lifecycle.
@MainActor
final class AppleWatchConnectionManager: NSObject, ObservableObject, @preconcurrency WCSessionDelegate {
    static let shared = AppleWatchConnectionManager()

    @Published private(set) var availability: AppleWatchAvailability = .checking
    @Published private(set) var workoutState: AppleWatchWorkoutState = .idle
    @Published var isEnabled: Bool {
        didSet { UserDefaults.standard.set(isEnabled, forKey: "appleWatch.live.enabled") }
    }

    private let healthStore = HKHealthStore()
    private var metricHandler: (@Sendable (MetricSample) -> Void)?
    private var session: WCSession?

    override private init() {
        isEnabled = UserDefaults.standard.bool(forKey: "appleWatch.live.enabled")
        super.init()
        activate()
    }

    var isInstalled: Bool { availability == .ready }

    func activate() {
        guard WCSession.isSupported() else {
            availability = .unavailable
            return
        }
        let session = WCSession.default
        self.session = session
        session.delegate = self
        session.activate()
        refresh()
    }

    func refresh() {
        guard let session else {
            availability = .unavailable
            return
        }
        guard session.activationState == .activated else {
            availability = .checking
            return
        }
        guard session.isPaired else {
            availability = .noPairedWatch
            return
        }
        availability = session.isWatchAppInstalled ? .ready : .installRequired
    }

    func enable() {
        guard availability == .ready else { return }
        isEnabled = true
    }

    func disable() {
        isEnabled = false
        workoutState = .idle
    }

    /// Launches the companion and waits for the Watch to confirm its workout is live.
    func startWorkout() async -> Bool {
        refresh()
        guard isEnabled, availability == .ready else {
            workoutState = .failed("R·ALLY is not installed on this Apple Watch.")
            return false
        }

        workoutState = .starting
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .running
        configuration.locationType = .outdoor

        do {
            try await healthStore.startWatchApp(toHandle: configuration)
        } catch {
            workoutState = .failed(error.localizedDescription)
            return false
        }

        for _ in 0..<20 {
            if workoutState == .live { return true }
            if case .failed = workoutState { return false }
            try? await Task.sleep(for: .milliseconds(400))
        }
        workoutState = .failed("The Watch did not confirm the workout.")
        return false
    }

    func resetWorkoutState() { workoutState = .idle }

    func setMetricHandler(_ handler: (@Sendable (MetricSample) -> Void)?) {
        metricHandler = handler
    }

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        Task { @MainActor in self.refresh() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {
        Task { @MainActor in self.availability = .checking }
    }

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        Task { @MainActor in self.activate() }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.refresh() }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let payload = AppleWatchPayload(message)
        Task { @MainActor in self.receive(payload) }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        let payload = AppleWatchPayload(userInfo)
        Task { @MainActor in self.receive(payload) }
    }

    private func receive(_ payload: AppleWatchPayload) {
        if let state = payload.workoutState {
            switch state {
            case "live": workoutState = .live
            case "failed": workoutState = .failed(payload.message ?? "Apple Watch could not start the workout.")
            case "ended": workoutState = .idle
            default: break
            }
        }

        guard let rawKind = payload.metric,
              let kind = MetricKind(rawValue: rawKind),
              let value = payload.value else { return }
        let timestamp = payload.elapsed ?? 0
        metricHandler?(MetricSample(kind: kind, value: value, timestamp: timestamp, source: .watch))
    }
}

/// Feeds live companion samples into Rally's normal source-priority pipeline.
final class WatchConnectivitySource: SupplementalHRSource {
    func start(handler: @escaping @Sendable (MetricSample) -> Void) {
        Task { @MainActor in AppleWatchConnectionManager.shared.setMetricHandler(handler) }
    }

    func stop() {
        Task { @MainActor in AppleWatchConnectionManager.shared.setMetricHandler(nil) }
    }
}

/// Garmin Health API post-sync client. Approval-gated; stub only in v1.
enum GarminHealthClient {
    static var isConfigured: Bool { false }
}
