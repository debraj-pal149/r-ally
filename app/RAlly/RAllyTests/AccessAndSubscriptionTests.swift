import Foundation
import Testing
@testable import RAlly

@Suite("Freemium access and returning-account routing")
struct AccessAndSubscriptionTests {
    @Test("A new signed-in account continues onboarding")
    func newAccountContinuesOnboarding() {
        let state = EvolveAccessState(setupCompleted: false)
        #expect(AccountAccessRouter.destination(isSignedIn: true, state: state) == .onboarding)
    }

    @Test("A returning account with free runs skips setup")
    func returningFreeAccountGoesHome() {
        var state = EvolveAccessState(setupCompleted: true)
        state.freeRunsCompleted = 4
        state.freeRunsRemaining = 6
        state.requiresPaywall = false
        #expect(AccountAccessRouter.destination(isSignedIn: true, state: state) == .home)
    }

    @Test("A returning exhausted account sees Evolve immediately")
    func returningExhaustedAccountSeesPaywall() {
        var state = EvolveAccessState(setupCompleted: true)
        state.freeRunsCompleted = 10
        state.freeRunsRemaining = 0
        state.canStartRun = false
        state.requiresPaywall = true
        #expect(AccountAccessRouter.destination(isSignedIn: true, state: state) == .paywall)
    }

    @Test("An active subscriber skips the paywall even after ten free runs")
    func subscriberGoesHome() {
        var state = EvolveAccessState(setupCompleted: true)
        state.freeRunsCompleted = 10
        state.freeRunsRemaining = 0
        state.subscriptionActive = true
        state.canStartRun = true
        state.requiresPaywall = false
        #expect(AccountAccessRouter.destination(isSignedIn: true, state: state) == .home)
    }

    @Test("Only completion nine shows the one-run warning")
    func ninthRunWarning() {
        var state = EvolveAccessState(setupCompleted: true)
        state.freeRunsCompleted = 8
        state.freeRunsRemaining = 2
        #expect(FreeRunMilestone.afterCompletion(state: state) == .none)

        state.freeRunsCompleted = 9
        state.freeRunsRemaining = 1
        #expect(FreeRunMilestone.afterCompletion(state: state) == .oneRemaining)

        state.freeRunsCompleted = 10
        state.freeRunsRemaining = 0
        #expect(FreeRunMilestone.afterCompletion(state: state) == .paywall)
    }

    @Test("Server state decoding keeps the server-authoritative limit")
    func decodesServerLimit() throws {
        let state = try EvolveAccessState.decode([
            "setupCompleted": true,
            "grantVersion": 1,
            "freeRunLimit": 20,
            "freeRunsCompleted": 10,
            "freeRunsRemaining": 10,
            "subscriptionActive": false,
            "canStartRun": true,
            "requiresPaywall": false,
        ])
        #expect(state.freeRunLimit == 20)
        #expect(state.freeRunsRemaining == 10)
    }

    @Test("Evolve identifiers remain stable")
    func productIdentifiers() {
        #expect(EvolveConfig.entitlementID == "rally_evolve")
        #expect(EvolveConfig.monthlyProductID == "com.rally.RAlly.evolve.monthly")
        #expect(EvolveConfig.annualProductID == "com.rally.RAlly.evolve.annual")
    }
}
