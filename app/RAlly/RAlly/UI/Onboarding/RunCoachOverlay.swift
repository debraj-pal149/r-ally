import SwiftUI

/// Modal spotlight coach — dim scrim + lit stand-in + dashed ring + white tip with caret.
struct RunCoachOverlay: View {
    @Environment(AppModel.self) private var model
    @AppStorage(AccountKeys.dayCoachPending) private var pending = false
    @AppStorage(RunCoach.stepKey) private var step = 0
    @State private var anchors = RunCoachAnchorStore.shared
    @State private var ready = false

    private var card: RunCoach.Card? {
        guard pending, step >= 0, step < RunCoach.cards.count else { return nil }
        return RunCoach.cards[step]
    }

    var body: some View {
        if let card {
            GeometryReader { geo in
                let origin = geo.frame(in: .global).origin
                let target = targetFrame(for: card.focus, origin: origin, in: geo.size)

                ZStack(alignment: .topLeading) {
                    Color.black.opacity(card.scrim)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        // Block underlying taps; tip + stand-in stay interactive.
                        .onTapGesture {}

                    if ready, let target {
                        litStandIn(for: card.focus, frame: target)
                            .position(x: target.midX, y: target.midY)
                            .onTapGesture { advance() }

                        tipBubble(card, target: target, canvas: geo.size)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .ignoresSafeArea()
            .accessibilityAddTraits(.isModal)
            .transition(.opacity)
            .onAppear {
                applyFocus(card.focus)
                refreshActivityTabFrameIfNeeded(for: card.focus)
                ready = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    withAnimation(Theme.spring) { ready = true }
                }
            }
            .onChange(of: step) { _, _ in
                if let next = self.card {
                    applyFocus(next.focus)
                    refreshActivityTabFrameIfNeeded(for: next.focus)
                    ready = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        withAnimation(Theme.spring) { ready = true }
                    }
                }
            }
        }
    }

    // MARK: - Target frame

    private func targetFrame(for focus: RunCoach.Focus, origin: CGPoint, in size: CGSize) -> CGRect? {
        let id: RunCoachAnchorID = {
            switch focus {
            case .start: return .start
            case .coach: return .coach
            case .activity: return .activityTab
            }
        }()
        if let global = anchors.frames[id] {
            return CGRect(
                x: global.minX - origin.x,
                y: global.minY - origin.y,
                width: global.width,
                height: global.height
            )
        }
        // Fallback layout-parity math so shots aren't empty if anchors lag.
        switch focus {
        case .start:
            let w = size.width - 44
            return CGRect(x: 22, y: size.height * 0.58, width: w, height: 52)
        case .coach:
            let w = size.width - 44
            return CGRect(x: 22, y: size.height * 0.46, width: w, height: 72)
        case .activity:
            // System TabView: four equal slots across the bar.
            let tabW = size.width / 4
            return CGRect(x: tabW, y: size.height - 72, width: tabW, height: 49)
        }
    }

    private func refreshActivityTabFrameIfNeeded(for focus: RunCoach.Focus) {
        guard focus == .activity else { return }
        #if os(iOS)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            if let frame = TabBarFrameFinder.globalFrame(matchingTitle: MainTab.activity.tabItemTitle)
                ?? TabBarFrameFinder.globalFrame(matchingTitle: MainTab.activity.title) {
                RunCoachAnchorStore.shared.update(.activityTab, frame: frame)
            }
        }
        #endif
    }

    // MARK: - Lit stand-ins

    @ViewBuilder
    private func litStandIn(for focus: RunCoach.Focus, frame: CGRect) -> some View {
        switch focus {
        case .start:
            Text("Let's R·ALLY")
                .font(Theme.display(20))
                .textCase(.uppercase)
                .tracking(1.5)
                .foregroundStyle(Theme.onAccent)
                .frame(width: frame.width, height: frame.height)
                .background(
                    Capsule().fill(
                        LinearGradient(
                            colors: [Theme.ember, Theme.emberDeep],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                )
                .overlay(dashedRing(Capsule(), pad: 6))
                .shadow(color: Theme.ember.opacity(0.55), radius: 14, y: 0)

        case .coach:
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("IN YOUR EAR")
                        .font(Theme.label(10))
                        .tracking(1.6)
                        .foregroundStyle(Theme.textSecondary)
                    Text(model.persona.name)
                        .font(Theme.body(16, .semibold))
                        .foregroundStyle(Theme.textPrimary)
                }
                Spacer()
                Text("CHANGE ▾")
                    .font(Theme.label(11, .bold))
                    .tracking(1)
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(width: frame.width, height: max(frame.height, 72))
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Theme.surfaceRaised)
            )
            .overlay(
                dashedRing(
                    RoundedRectangle(cornerRadius: 22, style: .continuous),
                    pad: 4
                )
            )
            .shadow(color: Theme.ember.opacity(0.45), radius: 12, y: 0)

        case .activity:
            VStack(spacing: 3) {
                Image(systemName: MainTab.activity.icon)
                    .font(.system(size: 16, weight: .black))
                Text(MainTab.activity.title)
                    .font(Theme.font(size: 9.5, weight: .black))
                    .tracking(1.0)
            }
            .foregroundStyle(Theme.emberSoft)
            .frame(width: max(frame.width, 72), height: max(frame.height, 52))
            .background(
                Capsule()
                    .fill(Color.black.opacity(0.92))
                    .overlay(
                        Capsule().fill(Theme.ember.opacity(0.22))
                    )
            )
            .overlay(dashedRing(Capsule(), pad: 5))
            .shadow(color: Theme.ember.opacity(0.5), radius: 12, y: 0)
        }
    }

    private func dashedRing<S: Shape>(_ shape: S, pad: CGFloat) -> some View {
        shape
            .stroke(
                AngularGradient(
                    colors: [.white.opacity(0.95), Theme.ember, .white.opacity(0.55), Theme.ember],
                    center: .center
                ),
                style: StrokeStyle(lineWidth: 2.5, dash: [6, 4])
            )
            .padding(-pad)
    }

    // MARK: - Tip bubble

    private func tipBubble(_ card: RunCoach.Card, target: CGRect, canvas: CGSize) -> some View {
        let tipWidth: CGFloat = min(272, canvas.width - 36)
        let preferAbove = card.caret == .down
        let estimatedH: CGFloat = 148
        let gap: CGFloat = 14

        var tipY: CGFloat
        if preferAbove {
            // Sit just above the target (critical for the low Activity tab).
            tipY = target.minY - gap - estimatedH
            if tipY < 52 {
                tipY = max(52, target.maxY + gap)
            }
        } else {
            tipY = target.maxY + gap
            if tipY + estimatedH > canvas.height - 24 {
                tipY = target.minY - gap - estimatedH
            }
        }
        tipY = max(52, min(tipY, canvas.height - estimatedH - 20))

        var tipX = target.midX - tipWidth / 2
        tipX = max(18, min(tipX, canvas.width - tipWidth - 18))

        let caretPointsDown = tipY + estimatedH * 0.55 < target.midY
        let caretX = min(max(target.midX - tipX, 28), tipWidth - 28)

        return VStack(spacing: 0) {
            if !caretPointsDown {
                caret(pointingDown: false)
                    .offset(x: caretX - tipWidth / 2)
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    Text("\(step + 1) / \(RunCoach.cards.count)")
                        .font(Theme.label(11, .bold))
                        .tracking(1)
                        .foregroundStyle(Color.black.opacity(0.45))
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Color.black.opacity(0.45))
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss tips")
                }

                Text(card.title)
                    .font(Theme.headline(20, .bold))
                    .foregroundStyle(Color.black.opacity(0.92))

                Text(card.body)
                    .font(Theme.body(14))
                    .foregroundStyle(Color.black.opacity(0.62))
                    .fixedSize(horizontal: false, vertical: true)

                HStack {
                    Spacer()
                    Button(card.action) { advance() }
                        .font(Theme.label(13, .bold))
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(
                            Capsule().fill(
                                LinearGradient(
                                    colors: [Theme.ember, Theme.emberDeep],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        )
                        .buttonStyle(.plain)
                }
            }
            .padding(16)
            .frame(width: tipWidth, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white)
            )
            .shadow(color: .black.opacity(0.35), radius: 18, y: 8)

            if caretPointsDown {
                caret(pointingDown: true)
                    .offset(x: caretX - tipWidth / 2)
            }
        }
        .position(x: tipX + tipWidth / 2, y: tipY + estimatedH / 2)
        .animation(Theme.spring, value: step)
    }

    private func caret(pointingDown: Bool) -> some View {
        CoachCaret()
            .fill(Color.white)
            .frame(width: 18, height: 10)
            .rotationEffect(.degrees(pointingDown ? 0 : 180))
    }

    // MARK: - Actions

    private func advance() {
        Haptics.tap()
        withAnimation(Theme.spring) {
            let next = step + 1
            if next >= RunCoach.cards.count {
                dismiss()
            } else {
                step = next
            }
        }
    }

    private func dismiss() {
        Haptics.selection()
        withAnimation(Theme.spring) {
            RunCoach.clear()
            pending = false
            step = 0
        }
    }

    private func applyFocus(_ focus: RunCoach.Focus) {
        switch focus {
        case .start:
            model.selectedTab = .run
            model.pendingHomeScroll = nil
        case .coach:
            model.selectedTab = .run
            model.pendingHomeScroll = nil
        case .activity:
            // Stay on Run so Home anchors remain; light the Activity tab stand-in.
            model.selectedTab = .run
            model.pendingHomeScroll = nil
        }
    }
}

private struct CoachCaret: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.closeSubpath()
        return p
    }
}
