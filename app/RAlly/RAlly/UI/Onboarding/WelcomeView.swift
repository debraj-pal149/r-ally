import SwiftUI

/// First open: website-hero energy. Huge condensed type, tight stack, crimson punch.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model

    private let ink = Color(red: 0.953, green: 0.941, blue: 0.945)
    private let mute = Color(red: 0.737, green: 0.698, blue: 0.706)

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            RadialGradient(
                colors: [Theme.ember.opacity(0.16), Color.clear],
                center: UnitPoint(x: 0.82, y: 0.38),
                startRadius: 4,
                endRadius: 280
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            RadialGradient(
                colors: [Theme.emberDeep.opacity(0.44), Color.clear],
                center: UnitPoint(x: -0.05, y: 1.12),
                startRadius: 40,
                endRadius: 460
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            Circle()
                .stroke(Theme.ember.opacity(0.26), lineWidth: 1)
                .frame(width: 360, height: 360)
                .offset(x: -180, y: 310)
                .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 0) {
                RallyBrandMark(height: 20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)

                // Site stacks bars → H1 with ~20pt air. No second bar row.
                accentBars
                    .padding(.top, 44)
                    .padding(.bottom, 16)

                headline
                    .accessibilityLabel("Run harder with a coach in your ear.")

                Text("Your own running coach, in your ear. Pace updates, encouragement, and a push when you need one.")
                    .font(Theme.body(14))
                    .foregroundStyle(mute)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 16)
                    .frame(maxWidth: 292, alignment: .leading)

                coachWhisper
                    .padding(.top, 22)

                Spacer(minLength: 24)

                VStack(alignment: .leading, spacing: 16) {
                    Button("Start") {
                        Haptics.heavy()
                        model.markWelcomeSeen()
                    }
                    .buttonStyle(RallyButtonStyle())

                    Button {
                        Haptics.selection()
                        model.markWelcomeSeen()
                    } label: {
                        HStack(spacing: 7) {
                            Text("Skip for now")
                                .font(Theme.body(14, .semibold))
                                .foregroundStyle(ink.opacity(0.9))
                            Text("→")
                                .font(Theme.label(12, .bold))
                                .foregroundStyle(Theme.ember)
                        }
                        .padding(.vertical, 5)
                        .overlay(alignment: .bottom) {
                            Rectangle()
                                .fill(Color.white.opacity(0.3))
                                .frame(height: 1)
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding(.bottom, 4)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 20)
        }
        .preferredColorScheme(.dark)
    }

    private var accentBars: some View {
        HStack(spacing: 9) {
            Capsule().fill(Theme.ember).frame(width: 34, height: 2)
            Capsule().fill(Theme.ember.opacity(0.24)).frame(width: 34, height: 2)
        }
        .accessibilityHidden(true)
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("RUN HARDER").foregroundStyle(ink)
            Text("WITH A COACH").foregroundStyle(ink)
            Text("IN YOUR EAR.").foregroundStyle(Theme.ember)
        }
        .font(Theme.display(60))
        .tracking(-1.6)
        .lineSpacing(-12)
        .minimumScaleFactor(0.58)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var coachWhisper: some View {
        HStack(spacing: 12) {
            MiniWaveMark()
            VStack(alignment: .leading, spacing: 3) {
                Text("THE WHIP · LIVE")
                    .font(Theme.label(9, .bold))
                    .tracking(1.5)
                    .foregroundStyle(Theme.ember)
                Text("You're right on pace.")
                    .font(Theme.body(13, .semibold))
                    .foregroundStyle(ink.opacity(0.92))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.055))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.white.opacity(0.1), lineWidth: 1)
                )
        )
    }
}

private struct MiniWaveMark: View {
    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(0..<5, id: \.self) { i in
                Capsule()
                    .fill(Theme.ember.opacity(i == 2 ? 1 : 0.5))
                    .frame(width: 2.5, height: CGFloat([9, 15, 22, 13, 10][i]))
            }
        }
        .frame(width: 26, height: 26)
        .accessibilityHidden(true)
    }
}
