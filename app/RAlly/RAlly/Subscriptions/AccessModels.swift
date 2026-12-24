import Foundation

struct EvolveAccessState: Equatable, Sendable {
    var setupCompleted = false
    var grantVersion = EvolveConfig.grantVersion
    var freeRunLimit = EvolveConfig.fallbackFreeRunLimit
    var freeRunsCompleted = 0
    var freeRunsRemaining = EvolveConfig.fallbackFreeRunLimit
    var subscriptionActive = false
    var subscriptionProductID: String?
    var subscriptionExpiresAt: Date?
    var activeReservationID: String?
    var canStartRun = true
    var requiresPaywall = false

    static func decode(_ value: Any) throws -> EvolveAccessState {
        guard let data = value as? [String: Any] else {
            throw AccessError.invalidServerResponse
        }
        let formatter = ISO8601DateFormatter()
        return EvolveAccessState(
            setupCompleted: data["setupCompleted"] as? Bool ?? false,
            grantVersion: data["grantVersion"] as? Int ?? EvolveConfig.grantVersion,
            freeRunLimit: data["freeRunLimit"] as? Int ?? EvolveConfig.fallbackFreeRunLimit,
            freeRunsCompleted: data["freeRunsCompleted"] as? Int ?? 0,
            freeRunsRemaining: data["freeRunsRemaining"] as? Int ?? EvolveConfig.fallbackFreeRunLimit,
            subscriptionActive: data["subscriptionActive"] as? Bool ?? false,
            subscriptionProductID: data["subscriptionProductId"] as? String,
            subscriptionExpiresAt: (data["subscriptionExpiresAt"] as? String).flatMap(formatter.date(from:)),
            activeReservationID: data["activeReservationId"] as? String,
            canStartRun: data["canStartRun"] as? Bool ?? true,
            requiresPaywall: data["requiresPaywall"] as? Bool ?? false
        )
    }
}

enum AccountAccessDestination: Equatable, Sendable {
    case onboarding
    case home
    case paywall
}

enum AccountAccessRouter {
    static func destination(isSignedIn: Bool, state: EvolveAccessState) -> AccountAccessDestination {
        guard isSignedIn, state.setupCompleted else { return .onboarding }
        return state.requiresPaywall && !state.subscriptionActive ? .paywall : .home
    }
}

enum FreeRunMilestone: Equatable, Sendable {
    case none
    case oneRemaining
    case paywall

    static func afterCompletion(state: EvolveAccessState) -> FreeRunMilestone {
        guard !state.subscriptionActive else { return .none }
        if state.freeRunsCompleted >= state.freeRunLimit { return .paywall }
        if state.freeRunsCompleted == state.freeRunLimit - 1 { return .oneRemaining }
        return .none
    }
}

enum AccessError: LocalizedError, Equatable {
    case signInRequired
    case invalidServerResponse
    case runAlreadyActive
    case freeRunsExhausted
    case purchaseUnavailable
    case underlying(String)

    var errorDescription: String? {
        switch self {
        case .signInRequired: return "Sign in to start a run."
        case .invalidServerResponse: return "RALLY could not verify your run access. Please try again."
        case .runAlreadyActive: return "Another run is already active on this account."
        case .freeRunsExhausted: return "Your free runs are complete. Choose Evolve to keep running."
        case .purchaseUnavailable: return "Purchases are not configured in this build yet."
        case .underlying(let message): return message
        }
    }
}

struct RunAuthorization: Equatable, Sendable {
    let runID: String
    let accessKind: String
}
