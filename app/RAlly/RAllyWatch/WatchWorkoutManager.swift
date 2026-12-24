import CoreMotion
import Foundation
import HealthKit
import WatchConnectivity

@MainActor
final class WatchWorkoutManager: NSObject, ObservableObject {
    static let shared = WatchWorkoutManager()

    @Published private(set) var isLive = false
    @Published private(set) var elapsed: TimeInterval = 0

    private let healthStore = HKHealthStore()
    private let altimeter = CMAltimeter()
    private var workoutSession: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var startedAt: Date?
    private var timer: Timer?
    private var lastSteps: Double?
    private var lastStepDate: Date?
    private var latestDistance: Double?
    private var gradeAnchor: (altitude: Double, distance: Double)?

    override private init() {
        super.init()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    func start(configuration: HKWorkoutConfiguration) async {
        guard !isLive else {
            send(["workoutState": "live"])
            return
        }

        do {
            let share: Set<HKSampleType> = [HKObjectType.workoutType()]
            let read = Set([
                HKQuantityType.quantityType(forIdentifier: .heartRate),
                HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning),
                HKQuantityType.quantityType(forIdentifier: .runningSpeed),
                HKQuantityType.quantityType(forIdentifier: .runningPower),
                HKQuantityType.quantityType(forIdentifier: .stepCount),
                HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned)
            ].compactMap { $0 })
            try await healthStore.requestAuthorization(toShare: share, read: read)

            let session = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
            let builder = session.associatedWorkoutBuilder()
            session.delegate = self
            builder.delegate = self
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: configuration)
            workoutSession = session
            self.builder = builder

            let start = Date()
            startedAt = start
            session.startActivity(with: start)
            try await builder.beginCollection(at: start)
            isLive = true
            startTimer()
            startAltitude()
            send(["workoutState": "live"])
        } catch {
            isLive = false
            send(["workoutState": "failed", "message": error.localizedDescription])
        }
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let startedAt = self.startedAt else { return }
                self.elapsed = Date().timeIntervalSince(startedAt)
            }
        }
    }

    private func startAltitude() {
        guard CMAltimeter.isRelativeAltitudeAvailable() else { return }
        altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
            guard let self, let meters = data?.relativeAltitude.doubleValue else { return }
            Task { @MainActor in self.processAltitude(meters) }
        }
    }

    private func processAltitude(_ meters: Double) {
        sendMetric("altitudeM", value: meters)
        guard let distance = latestDistance else { return }
        guard let anchor = gradeAnchor else {
            gradeAnchor = (meters, distance)
            return
        }
        let horizontal = distance - anchor.distance
        guard horizontal >= 5 else { return }
        let grade = max(-30, min(30, (meters - anchor.altitude) / horizontal * 100))
        sendMetric("gradePercent", value: grade)
        gradeAnchor = (meters, distance)
    }

    private func sendMetric(_ kind: String, value: Double) {
        send(["metric": kind, "value": value, "elapsed": elapsed])
    }

    private func send(_ payload: [String: Any]) {
        let session = WCSession.default
        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil)
        } else {
            session.transferUserInfo(payload)
        }
    }

    private func process(_ type: HKSampleType, statistics: HKStatistics) {
        guard let quantityType = type as? HKQuantityType else { return }
        switch quantityType.identifier {
        case HKQuantityTypeIdentifier.heartRate.rawValue:
            if let q = statistics.mostRecentQuantity() {
                sendMetric("heartRateBpm", value: q.doubleValue(for: .count().unitDivided(by: .minute())))
            }
        case HKQuantityTypeIdentifier.distanceWalkingRunning.rawValue:
            if let q = statistics.sumQuantity() {
                let distance = q.doubleValue(for: .meter())
                latestDistance = distance
                sendMetric("distanceM", value: distance)
            }
        case HKQuantityTypeIdentifier.runningSpeed.rawValue:
            if let q = statistics.mostRecentQuantity() {
                let speed = q.doubleValue(for: .meter().unitDivided(by: .second()))
                sendMetric("speedMps", value: speed)
                if speed > 0.2 { sendMetric("paceSecPerKm", value: 1000 / speed) }
            }
        case HKQuantityTypeIdentifier.runningPower.rawValue:
            if let q = statistics.mostRecentQuantity() {
                sendMetric("powerWatts", value: q.doubleValue(for: .watt()))
            }
        case HKQuantityTypeIdentifier.activeEnergyBurned.rawValue:
            if let q = statistics.sumQuantity() {
                sendMetric("activeEnergyKcal", value: q.doubleValue(for: .kilocalorie()))
            }
        case HKQuantityTypeIdentifier.stepCount.rawValue:
            guard let steps = statistics.sumQuantity()?.doubleValue(for: .count()) else { return }
            let now = Date()
            if let lastSteps, let lastStepDate {
                let seconds = now.timeIntervalSince(lastStepDate)
                if seconds > 0 { sendMetric("cadenceSpm", value: (steps - lastSteps) * 60 / seconds) }
            }
            lastSteps = steps
            lastStepDate = now
        default:
            break
        }
    }
}

extension WatchWorkoutManager: @preconcurrency HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(
        _ workoutBuilder: HKLiveWorkoutBuilder,
        didCollectDataOf collectedTypes: Set<HKSampleType>
    ) {
        Task { @MainActor in
            for type in collectedTypes {
                guard let quantityType = type as? HKQuantityType,
                      let statistics = workoutBuilder.statistics(for: quantityType) else { continue }
                self.process(quantityType, statistics: statistics)
            }
        }
    }
}

extension WatchWorkoutManager: @preconcurrency HKWorkoutSessionDelegate {
    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState,
        date: Date
    ) {
        guard toState == .ended else { return }
        Task { @MainActor in
            self.timer?.invalidate()
            self.altimeter.stopRelativeAltitudeUpdates()
            self.isLive = false
            self.send(["workoutState": "ended"])
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in
            self.isLive = false
            self.send(["workoutState": "failed", "message": error.localizedDescription])
        }
    }
}

extension WatchWorkoutManager: @preconcurrency WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {}
}
