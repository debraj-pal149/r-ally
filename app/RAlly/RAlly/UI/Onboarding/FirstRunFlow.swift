import SwiftUI

/// Post-welcome setup: mandatory account → coach → optional name.
struct FirstRunFlow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var modelContext
    @State private var step = 0
    @State private var account = AccountController.shared
    @State private var access = AccessController.shared
    @State private var isFinishing = false
    private let stepCount = 3

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            RadialGradient(
                colors: [Theme.ember.opacity(0.18), Color.clear],
                center: UnitPoint(x: 0.92, y: 0.0),
                startRadius: 8,
                endRadius: 380
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                topChrome
                    .padding(.horizontal, 24)
                    .padding(.top, 12)

                Group {
                    switch step {
                    case 0: accountStep
                    case 1: coachStep
                    default: nameStep
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 26)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                bottomActions
                    .padding(.horizontal, 24)
                    .padding(.bottom, 22)
                    .padding(.top, 12)
            }
        }
        .foregroundStyle(Theme.textPrimary)
        .onAppear {
            #if DEBUG
            if UserDefaults.standard.object(forKey: "rally.debugSetupStep") != nil {
                step = UserDefaults.standard.integer(forKey: "rally.debugSetupStep")
            }
            #endif
        }
    }

    private var topChrome: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("R·ALLY")
                    .font(Theme.label(11, .bold))
                    .tracking(3.6)
                    .foregroundStyle(Theme.textMuted)
                Spacer()
                Text("\(step + 1) / \(stepCount)")
                    .font(Theme.label(12, .bold))
                    .tracking(1.6)
                    .foregroundStyle(Theme.ember)
            }

            HStack(spacing: 5) {
                ForEach(0..<stepCount, id: \.self) { i in
                    Capsule()
                        .fill(i <= step ? Theme.ember : Theme.hairline)
                        .frame(height: 2.5)
                }
            }
            .accessibilityLabel("Step \(step + 1) of \(stepCount)")
        }
    }

    private var coachStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            setupHeadline(line1: "WHO'S IN", line2: "YOUR EAR?")
            Text("Not just one coach. Pick the voice that pushes you to keep moving. Hear them before you choose.")
                .font(Theme.body(14))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
                .frame(maxWidth: 320, alignment: .leading)

            PersonaPicker(preview: true, source: "onboarding", style: .carousel, showsHeader: false)
                .padding(.top, 20)
        }
    }

    private var accountStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            setupHeadline(line1: "KEEP YOUR", line2: "RUNS SAFE")
            Text("Create a free account so your runs stay safe and your allowance follows you across devices. Your first \(access.state.freeRunLimit) runs are on us.")
                .font(Theme.body(14))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
                .frame(maxWidth: 320, alignment: .leading)

            Spacer(minLength: 28)

            Group {
                if account.isSignedIn {
                    let label = {
                        let name = account.displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        if !name.isEmpty { return name }
                        return account.profileSubtitle ?? "your profile"
                    }()
                    Text("Signed in as \(label).")
                        .font(Theme.body(15, .semibold))
                        .foregroundStyle(Theme.ember)
                } else {
                    SignInButtons(
                        busy: account.isBusy,
                        onGoogle: { Task { await account.signInGoogle() } },
                        onApple: { Task { await account.signInApple() } }
                    )
                }
            }

            if account.isSignedIn {
                Text(access.freeRunStatusText)
                    .font(Theme.label(12, .bold))
                    .tracking(0.8)
                    .foregroundStyle(Theme.evolveSuccess)
                    .padding(.top, 12)
            }

            Spacer(minLength: 12)

            if let err = account.lastError, !err.isEmpty {
                Text(err)
                    .font(Theme.body(13))
                    .foregroundStyle(Theme.emberSoft)
                    .padding(.top, 10)
            }
        }
        .onAppear {
            account.configure(modelContext: modelContext, appModel: model)
        }
    }

    private var nameStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            setupHeadline(line1: "WHAT SHOULD", line2: "WE CALL YOU?")
            Text("Optional. Change it anytime in Corner.")
                .font(Theme.body(14))
                .foregroundStyle(Theme.textSecondary)
                .padding(.top, 14)

            Spacer(minLength: 40)

            TextField("Your name", text: Bindable(model).name)
                .font(Theme.display(40))
                .tracking(-0.8)
                .foregroundStyle(Theme.textPrimary)
                .tint(Theme.ember)
                .padding(.bottom, 16)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(Theme.ember)
                        .frame(height: 2.5)
                }
                .submitLabel(.continue)
                .onSubmit { finish() }

            Text("Weight for calories is in Corner.")
                .font(Theme.body(12))
                .foregroundStyle(Theme.textMuted)
                .padding(.top, 16)

            Spacer(minLength: 12)
        }
    }

    /// Poster setup titles: white line + crimson line, compressed, tight leading.
    private func setupHeadline(line1: String, line2: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(line1)
                .foregroundStyle(Theme.textPrimary)
            Text(line2)
                .foregroundStyle(Theme.ember)
        }
        .font(Theme.display(46))
        .tracking(-1.2)
        .lineSpacing(-8)
        .minimumScaleFactor(0.72)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var bottomActions: some View {
        VStack(spacing: 14) {
            Button(continueTitle) {
                if step == stepCount - 1 {
                    model.prepareDevicePermissions()
                }
                advance()
            }
            .buttonStyle(RallyButtonStyle())
            .disabled((step == 0 && !account.isSignedIn) || isFinishing)

            if step == 1 {
                Button("Skip, keep \(model.persona.name)") {
                    Haptics.selection()
                    advance()
                }
                .font(Theme.label(13, .bold))
                .tracking(0.4)
                .foregroundStyle(Theme.textMuted)
                .frame(minHeight: 36)
            }
        }
    }

    private var continueTitle: String {
        switch step {
        case 0: return account.isSignedIn ? "Continue" : "Sign in to continue"
        case 1: return "This is my coach"
        default:
            if isFinishing { return "Finishing setup…" }
            return model.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Skip for now" : "Let's go"
        }
    }

    private func advance() {
        Haptics.tap()
        withAnimation(Theme.spring) {
            if step < stepCount - 1 {
                step += 1
            } else {
                finish()
            }
        }
    }

    private func finish() {
        guard account.isSignedIn, !isFinishing else { return }
        isFinishing = true
        Task {
            do {
                try await account.completeSetup()
                model.completeOnboarding()
            } catch {
                account.lastError = error.localizedDescription
            }
            isFinishing = false
        }
    }
}
