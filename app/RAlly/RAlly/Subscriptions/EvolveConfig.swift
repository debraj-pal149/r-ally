import Foundation

enum EvolveConfig {
    static let entitlementID = "rally_evolve"
    static let offeringID = "evolve"
    static let monthlyProductID = "com.rally.RAlly.evolve.monthly"
    static let annualProductID = "com.rally.RAlly.evolve.annual"
    static let firebaseRegion = "asia-south1"
    static let grantVersion = 1
    static let fallbackFreeRunLimit = 10

    static var revenueCatPublicAPIKey: String {
        (Bundle.main.object(forInfoDictionaryKey: "REVENUECAT_PUBLIC_API_KEY") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum EvolvePlanPeriod: String, CaseIterable, Sendable {
    case monthly
    case annual
}

struct EvolvePlan: Identifiable, Equatable, Sendable {
    var id: String { productID }
    let productID: String
    let period: EvolvePlanPeriod
    let displayPrice: String
    let detail: String

    static let monthlyFallback = EvolvePlan(
        productID: EvolveConfig.monthlyProductID,
        period: .monthly,
        displayPrice: "$7.99",
        detail: "per month"
    )

    static let annualFallback = EvolvePlan(
        productID: EvolveConfig.annualProductID,
        period: .annual,
        displayPrice: "$80.99",
        detail: "per year · about $6.75/month · save 15%"
    )
}
