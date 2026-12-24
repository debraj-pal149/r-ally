import Foundation
import Observation
import StoreKit
#if canImport(RevenueCat)
@preconcurrency import RevenueCat
#endif

@MainActor
@Observable
final class PurchaseService {
    static let shared = PurchaseService()

    private(set) var plans: [EvolvePlan] = [.monthlyFallback, .annualFallback]
    private(set) var subscriptionActive = false
    private(set) var isLoading = false
    private(set) var isConfigured = false
    var lastError: String?

    @ObservationIgnored private var configuredUserID: String?
    @ObservationIgnored private var transactionTask: Task<Void, Never>?
    #if canImport(RevenueCat)
    @ObservationIgnored private var packagesByProductID: [String: Package] = [:]
    @ObservationIgnored private var revenueCatConfigured = false
    #endif

    private init() {}

    deinit {
        transactionTask?.cancel()
    }

    var isUsingLocalStoreKit: Bool {
        #if DEBUG
        EvolveConfig.revenueCatPublicAPIKey.isEmpty
        #else
        false
        #endif
    }

    func configure(userID: String) async {
        guard configuredUserID != userID || !isConfigured else {
            await refresh()
            return
        }
        configuredUserID = userID
        lastError = nil

        #if canImport(RevenueCat)
        let key = EvolveConfig.revenueCatPublicAPIKey
        if !key.isEmpty {
            if !revenueCatConfigured {
                Purchases.configure(withAPIKey: key, appUserID: userID)
                revenueCatConfigured = true
            } else {
                await logInRevenueCat(userID: userID)
            }
            isConfigured = true
            await refreshRevenueCat()
            return
        }
        #endif

        #if DEBUG
        isConfigured = true
        startTransactionListenerIfNeeded()
        await refreshLocalStoreKit()
        #else
        isConfigured = false
        lastError = AccessError.purchaseUnavailable.localizedDescription
        #endif
    }

    func refresh() async {
        guard isConfigured else { return }
        if isUsingLocalStoreKit {
            await refreshLocalStoreKit()
        } else {
            #if canImport(RevenueCat)
            await refreshRevenueCat()
            #endif
        }
    }

    func purchase(_ plan: EvolvePlan) async throws {
        guard isConfigured else { throw AccessError.purchaseUnavailable }
        isLoading = true
        lastError = nil
        defer { isLoading = false }

        if isUsingLocalStoreKit {
            try await purchaseWithLocalStoreKit(plan)
            return
        }

        #if canImport(RevenueCat)
        guard let package = packagesByProductID[plan.productID] else {
            throw AccessError.purchaseUnavailable
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            Purchases.shared.purchase(package: package) { [weak self] _, customerInfo, error, userCancelled in
                Task { @MainActor in
                    if userCancelled {
                        continuation.resume(returning: ())
                    } else if let error {
                        continuation.resume(throwing: AccessError.underlying(error.localizedDescription))
                    } else {
                        self?.subscriptionActive = customerInfo?.entitlements[EvolveConfig.entitlementID]?.isActive == true
                        continuation.resume(returning: ())
                    }
                }
            }
        }
        #else
        throw AccessError.purchaseUnavailable
        #endif
    }

    func restorePurchases() async throws {
        guard isConfigured else { throw AccessError.purchaseUnavailable }
        isLoading = true
        lastError = nil
        defer { isLoading = false }

        if isUsingLocalStoreKit {
            try await AppStore.sync()
            await refreshLocalEntitlement()
            return
        }

        #if canImport(RevenueCat)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            Purchases.shared.restorePurchases { [weak self] customerInfo, error in
                Task { @MainActor in
                    if let error {
                        continuation.resume(throwing: AccessError.underlying(error.localizedDescription))
                    } else {
                        self?.subscriptionActive = customerInfo?.entitlements[EvolveConfig.entitlementID]?.isActive == true
                        continuation.resume(returning: ())
                    }
                }
            }
        }
        #else
        throw AccessError.purchaseUnavailable
        #endif
    }

    private func refreshLocalStoreKit() async {
        do {
            let products = try await Product.products(for: [
                EvolveConfig.monthlyProductID,
                EvolveConfig.annualProductID,
            ])
            if !products.isEmpty {
                plans = products.compactMap(Self.plan(from:)).sorted { lhs, rhs in
                    lhs.period == .monthly && rhs.period == .annual
                }
            }
            await refreshLocalEntitlement()
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func purchaseWithLocalStoreKit(_ plan: EvolvePlan) async throws {
        let products = try await Product.products(for: [plan.productID])
        guard let product = products.first else { throw AccessError.purchaseUnavailable }
        let result = try await product.purchase()
        switch result {
        case .success(let verification):
            let transaction = try Self.verified(verification)
            await transaction.finish()
            await refreshLocalEntitlement()
        case .userCancelled, .pending:
            return
        @unknown default:
            throw AccessError.invalidServerResponse
        }
    }

    private func refreshLocalEntitlement() async {
        var active = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            guard transaction.productID == EvolveConfig.monthlyProductID ||
                    transaction.productID == EvolveConfig.annualProductID else { continue }
            guard transaction.revocationDate == nil else { continue }
            if let expiration = transaction.expirationDate, expiration <= Date() { continue }
            active = true
            break
        }
        subscriptionActive = active
    }

    private func startTransactionListenerIfNeeded() {
        guard transactionTask == nil else { return }
        transactionTask = Task { [weak self] in
            for await _ in Transaction.updates {
                guard !Task.isCancelled else { return }
                await self?.refreshLocalEntitlement()
            }
        }
    }

    private static func verified<T>(_ result: StoreKit.VerificationResult<T>) throws -> T {
        switch result {
        case .verified(let value): return value
        case .unverified(_, let error): throw error
        }
    }

    private static func plan(from product: Product) -> EvolvePlan? {
        let period: EvolvePlanPeriod
        let detail: String
        switch product.id {
        case EvolveConfig.monthlyProductID:
            period = .monthly
            detail = "per month"
        case EvolveConfig.annualProductID:
            period = .annual
            detail = "per year · best value"
        default:
            return nil
        }
        return EvolvePlan(productID: product.id, period: period, displayPrice: product.displayPrice, detail: detail)
    }

    #if canImport(RevenueCat)
    private func logInRevenueCat(userID: String) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            Purchases.shared.logIn(userID) { _, _, error in
                Task { @MainActor in
                    if let error { self.lastError = error.localizedDescription }
                    continuation.resume(returning: ())
                }
            }
        }
    }

    private func refreshRevenueCat() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            Purchases.shared.getOfferings { [weak self] offerings, error in
                Task { @MainActor in
                    guard let self else {
                        continuation.resume(returning: ())
                        return
                    }
                    if let error {
                        self.lastError = error.localizedDescription
                        continuation.resume(returning: ())
                        return
                    }
                    let offering = offerings?.offering(identifier: EvolveConfig.offeringID) ?? offerings?.current
                    guard let offering else {
                        self.lastError = "RALLY Evolve products are not available yet."
                        continuation.resume(returning: ())
                        return
                    }
                    let packages = offering.availablePackages
                    self.packagesByProductID = Dictionary(
                        uniqueKeysWithValues: packages.map { ($0.storeProduct.productIdentifier, $0) }
                    )
                    let mapped = packages.compactMap { package -> EvolvePlan? in
                        let id = package.storeProduct.productIdentifier
                        let period: EvolvePlanPeriod
                        let detail: String
                        switch id {
                        case EvolveConfig.monthlyProductID:
                            period = .monthly
                            detail = "per month"
                        case EvolveConfig.annualProductID:
                            period = .annual
                            detail = "per year · best value"
                        default:
                            return nil
                        }
                        return EvolvePlan(
                            productID: id,
                            period: period,
                            displayPrice: package.storeProduct.localizedPriceString,
                            detail: detail
                        )
                    }
                    if !mapped.isEmpty {
                        self.plans = mapped.sorted { $0.period == .monthly && $1.period == .annual }
                    }
                    Purchases.shared.getCustomerInfo { [weak self] customerInfo, customerError in
                        Task { @MainActor in
                            if let customerError { self?.lastError = customerError.localizedDescription }
                            self?.subscriptionActive = customerInfo?.entitlements[EvolveConfig.entitlementID]?.isActive == true
                            continuation.resume(returning: ())
                        }
                    }
                }
            }
        }
    }
    #endif
}
