import Foundation
import Observation
@preconcurrency import FirebaseFunctions

private struct PendingRunCompletion: Codable, Equatable {
    let uid: String
    let runID: String
    let workoutID: String
}

private struct ActiveRunReservation: Codable, Equatable {
    let uid: String
    let runID: String
}

@MainActor
@Observable
final class AccessController {
    static let shared = AccessController()

    private(set) var state = EvolveAccessState()
    private(set) var isLoading = false
    private(set) var isReady = false
    var lastError: String?
    var showNinthRunWarning = false
    var shouldPresentPaywallAfterSummary = false

    @ObservationIgnored private let functions = Functions.functions(region: EvolveConfig.firebaseRegion)
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let purchaseService = PurchaseService.shared
    @ObservationIgnored private var configuredUID: String?

    private let activeRunKey = "rally.access.activeRun.v1"
    private let pendingCompletionKey = "rally.access.pendingCompletion.v1"

    private init() {}

    var freeRunStatusText: String {
        if state.subscriptionActive { return "RALLY Evolve active" }
        let noun = state.freeRunsRemaining == 1 ? "run" : "runs"
        return "\(state.freeRunsRemaining) free \(noun) left"
    }

    @discardableResult
    func configureForCurrentUser() async throws -> EvolveAccessState {
        guard let uid = AuthService.shared.current?.uid else {
            resetForSignOut()
            throw AccessError.signInRequired
        }
        isLoading = true
        lastError = nil
        defer { isLoading = false }
        do {
            configuredUID = uid
            await purchaseService.configure(userID: uid)
            let serverState = try await callInitializeState(
                legacySetupCompleted: defaults.bool(forKey: "didOnboard")
            )
            state = serverState
            isReady = true

            if purchaseService.subscriptionActive != state.subscriptionActive {
                #if DEBUG
                if purchaseService.isUsingLocalStoreKit {
                    applyLocalSubscriptionForTesting()
                } else {
                    state = try await callState(function: "refreshSubscription")
                }
                #else
                state = try await callState(function: "refreshSubscription")
                #endif
            }
            try await retryPendingCompletionIfNeeded()
            return state
        } catch {
            lastError = error.localizedDescription
            throw error
        }
    }

    @discardableResult
    func refresh() async throws -> EvolveAccessState {
        guard configuredUID == AuthService.shared.current?.uid, configuredUID != nil else {
            return try await configureForCurrentUser()
        }
        state = try await callState(function: "getAccessState")
        isReady = true
        return state
    }

    func completeSetup() async throws {
        state = try await callState(function: "completeSetup")
        isReady = true
    }

    func authorizeRun() async throws -> RunAuthorization {
        guard AuthService.shared.isSignedIn else { throw AccessError.signInRequired }
        lastError = nil
        try await retryPendingCompletionIfNeeded()

        #if DEBUG
        if purchaseService.isUsingLocalStoreKit && purchaseService.subscriptionActive {
            let runID = UUID().uuidString
            saveActiveRun(ActiveRunReservation(uid: configuredUID ?? "local", runID: runID))
            applyLocalSubscriptionForTesting()
            return RunAuthorization(runID: runID, accessKind: "evolve-local")
        }
        #endif

        if let abandoned = loadActiveRun(), abandoned.uid == configuredUID {
            _ = try? await functions.httpsCallable("releaseRunReservation").call(["runId": abandoned.runID])
            clearActiveRun()
        }

        let runID = UUID().uuidString
        let result = try await functions.httpsCallable("authorizeRun").call(["runId": runID])
        guard let payload = result.data as? [String: Any],
              let allowed = payload["allowed"] as? Bool,
              let accessKind = payload["accessKind"] as? String,
              let nestedState = payload["state"] else {
            throw AccessError.invalidServerResponse
        }
        state = try EvolveAccessState.decode(nestedState)
        guard allowed else {
            switch payload["reason"] as? String {
            case "free_runs_exhausted": throw AccessError.freeRunsExhausted
            case "another_run_active": throw AccessError.runAlreadyActive
            default: throw AccessError.invalidServerResponse
            }
        }
        saveActiveRun(ActiveRunReservation(uid: configuredUID ?? "", runID: runID))
        return RunAuthorization(runID: runID, accessKind: accessKind)
    }

    func completeRun(workoutID: UUID) async {
        guard let active = loadActiveRun(), active.uid == configuredUID else { return }

        #if DEBUG
        if purchaseService.isUsingLocalStoreKit && purchaseService.subscriptionActive {
            clearActiveRun()
            applyLocalSubscriptionForTesting()
            return
        }
        #endif

        let pending = PendingRunCompletion(
            uid: active.uid,
            runID: active.runID,
            workoutID: workoutID.uuidString
        )
        savePendingCompletion(pending)
        do {
            try await submit(pending)
        } catch {
            lastError = "Your run is saved. RALLY will sync the free-run count when you are online."
        }
    }

    func cancelAuthorizedRun() async {
        guard let active = loadActiveRun(), active.uid == configuredUID else { return }
        #if DEBUG
        if purchaseService.isUsingLocalStoreKit && purchaseService.subscriptionActive {
            clearActiveRun()
            return
        }
        #endif
        _ = try? await functions.httpsCallable("releaseRunReservation").call(["runId": active.runID])
        clearActiveRun()
    }

    func refreshSubscriptionAfterPurchase() async throws {
        await purchaseService.refresh()
        #if DEBUG
        if purchaseService.isUsingLocalStoreKit {
            applyLocalSubscriptionForTesting()
            return
        }
        #endif
        state = try await callState(function: "refreshSubscription")
    }

    func deleteServerAccessState() async throws {
        _ = try await functions.httpsCallable("deleteAccessState").call()
        clearPendingCompletion()
        clearActiveRun()
        resetForSignOut()
    }

    func resetForSignOut() {
        configuredUID = nil
        state = EvolveAccessState()
        isReady = false
        lastError = nil
        showNinthRunWarning = false
        shouldPresentPaywallAfterSummary = false
    }

    private func retryPendingCompletionIfNeeded() async throws {
        guard let pending = loadPendingCompletion() else { return }
        try await submit(pending)
    }

    private func submit(_ pending: PendingRunCompletion) async throws {
        let result = try await functions.httpsCallable("completeRun").call([
            "runId": pending.runID,
            "workoutId": pending.workoutID,
        ])
        guard let payload = result.data as? [String: Any], let nestedState = payload["state"] else {
            throw AccessError.invalidServerResponse
        }
        state = try EvolveAccessState.decode(nestedState)
        clearPendingCompletion()
        clearActiveRun()
        switch FreeRunMilestone.afterCompletion(state: state) {
        case .none:
            break
        case .oneRemaining:
            showNinthRunWarning = true
        case .paywall:
            shouldPresentPaywallAfterSummary = true
        }
    }

    private func callState(function name: String) async throws -> EvolveAccessState {
        let result = try await functions.httpsCallable(name).call()
        return try EvolveAccessState.decode(result.data)
    }

    private func callInitializeState(legacySetupCompleted: Bool) async throws -> EvolveAccessState {
        let result = try await functions.httpsCallable("initializeAccess").call([
            "legacySetupCompleted": legacySetupCompleted,
        ])
        return try EvolveAccessState.decode(result.data)
    }

    private func savePendingCompletion(_ value: PendingRunCompletion) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: pendingCompletionKey)
        }
    }

    private func loadPendingCompletion() -> PendingRunCompletion? {
        guard let data = defaults.data(forKey: pendingCompletionKey) else { return nil }
        guard let value = try? JSONDecoder().decode(PendingRunCompletion.self, from: data),
              value.uid == configuredUID else { return nil }
        return value
    }

    private func clearPendingCompletion() {
        defaults.removeObject(forKey: pendingCompletionKey)
    }

    private func saveActiveRun(_ value: ActiveRunReservation) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: activeRunKey)
        }
    }

    private func loadActiveRun() -> ActiveRunReservation? {
        guard let data = defaults.data(forKey: activeRunKey) else { return nil }
        return try? JSONDecoder().decode(ActiveRunReservation.self, from: data)
    }

    private func clearActiveRun() {
        defaults.removeObject(forKey: activeRunKey)
    }

    #if DEBUG
    private func applyLocalSubscriptionForTesting() {
        state.subscriptionActive = purchaseService.subscriptionActive
        state.requiresPaywall = !purchaseService.subscriptionActive && state.freeRunsRemaining == 0
        state.canStartRun = purchaseService.subscriptionActive || state.freeRunsRemaining > 0
    }
    #endif
}
