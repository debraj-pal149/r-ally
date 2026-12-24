import SwiftUI

struct EvolvePaywallView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var access = AccessController.shared
    @State private var purchases = PurchaseService.shared
    @State private var selectedProductID = EvolveConfig.annualProductID
    @State private var message: String?

    var body: some View {
        ZStack {
            Atmosphere(intensity: 1.2)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    benefitCard
                    plans
                    purchaseButton
                    supportingActions
                    renewalCopy
                }
                .padding(.horizontal, 22)
                .padding(.top, 18)
                .padding(.bottom, 36)
            }
        }
        .foregroundStyle(Theme.textPrimary)
        .navigationBarHidden(true)
        .task {
            guard let uid = AuthService.shared.current?.uid else {
                model.route = .onboarding
                return
            }
            await purchases.configure(userID: uid)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                RallyBrandMark(height: 26)
                Spacer()
                Button("Not now") { model.route = .home }
                    .font(Theme.label(13, .bold))
                    .foregroundStyle(Theme.textSecondary)
            }

            PosterText(text: "Evolve with\nR·ALLY", size: 48, color: Theme.textPrimary)
            Text("Your free runs are complete. Keep your coach in your ear on every run.")
                .font(Theme.body(16))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var benefitCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "infinity")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(Theme.evolveSuccess)
                .frame(width: 42, height: 42)
                .background(Theme.evolveSuccess.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text("UNLIMITED RUNS")
                    .font(Theme.label(14, .bold))
                    .tracking(1.2)
                Text("No run limits while Evolve is active.")
                    .font(Theme.body(13))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
        }
        .padding(18)
        .rallyRowFill(in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous), accent: Theme.evolveSuccess)
    }

    private var plans: some View {
        VStack(spacing: 12) {
            ForEach(purchases.plans) { plan in
                planButton(plan)
            }
        }
    }

    private func planButton(_ plan: EvolvePlan) -> some View {
        let selected = selectedProductID == plan.productID
        return Button {
            Haptics.selection()
            selectedProductID = plan.productID
        } label: {
            HStack(spacing: 14) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(selected ? Theme.evolveHighlight : Theme.textMuted)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(plan.period == .annual ? "Annual" : "Monthly")
                            .font(Theme.headline(18, .bold))
                        if plan.period == .annual {
                            Text("SAVE 15%")
                                .font(Theme.label(10, .bold))
                                .tracking(0.8)
                                .foregroundStyle(Theme.onAccent)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Theme.evolveHighlight, in: Capsule())
                        }
                    }
                    Text(plan.detail)
                        .font(Theme.body(12))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Text(plan.displayPrice)
                    .font(Theme.numeric(21, .bold))
                    .monospacedDigit()
            }
            .padding(18)
            .background(
                selected ? Theme.evolvePlanSelected : Theme.evolvePlanSurface,
                in: RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous)
                    .stroke(selected ? Theme.evolveHighlight : Theme.hairline, lineWidth: selected ? 2 : 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(plan.period == .annual ? "Annual" : "Monthly"), \(plan.displayPrice), \(plan.detail)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var purchaseButton: some View {
        VStack(spacing: 10) {
            Button(purchases.isLoading ? "Working…" : "Start Evolve") {
                Task { await buySelectedPlan() }
            }
            .buttonStyle(RallyButtonStyle())
            .disabled(purchases.isLoading || selectedPlan == nil)

            if let message {
                Text(message)
                    .font(Theme.body(13))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            } else if let error = purchases.lastError ?? access.lastError {
                Text(error)
                    .font(Theme.body(13))
                    .foregroundStyle(Theme.evolveHighlight)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var supportingActions: some View {
        VStack(spacing: 14) {
            Button("Restore Purchases") {
                Task { await restore() }
            }
            Button("Manage Subscription") {
                if let url = URL(string: "https://apps.apple.com/account/subscriptions") { openURL(url) }
            }
            HStack(spacing: 18) {
                Link("Privacy Policy", destination: AppLinks.privacy)
                Link("Terms of Use", destination: AppLinks.terms)
            }
        }
        .font(Theme.label(13, .semibold))
        .foregroundStyle(Theme.textSecondary)
        .frame(maxWidth: .infinity)
    }

    private var renewalCopy: some View {
        Text("Payment is charged to your Apple Account when you confirm. The subscription renews automatically at the selected price and period unless cancelled at least 24 hours before the current period ends. Manage or cancel it in your Apple Account subscriptions.")
            .font(Theme.body(11))
            .foregroundStyle(Theme.textMuted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }

    private var selectedPlan: EvolvePlan? {
        purchases.plans.first { $0.productID == selectedProductID }
    }

    private func buySelectedPlan() async {
        guard let selectedPlan else { return }
        message = nil
        do {
            try await purchases.purchase(selectedPlan)
            guard purchases.subscriptionActive else { return }
            try await access.refreshSubscriptionAfterPurchase()
            Haptics.success()
            model.route = .home
        } catch {
            message = error.localizedDescription
        }
    }

    private func restore() async {
        message = nil
        do {
            try await purchases.restorePurchases()
            try await access.refreshSubscriptionAfterPurchase()
            if purchases.subscriptionActive {
                Haptics.success()
                model.route = .home
            } else {
                message = "No active RALLY Evolve subscription was found."
            }
        } catch {
            message = error.localizedDescription
        }
    }
}
