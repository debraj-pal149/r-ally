import SwiftUI
import AVFoundation

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var showAppleWatchSetup = false
    @State private var settingsWeightText = ""
    @StateObject private var appleWatch = AppleWatchConnectionManager.shared

    var body: some View {
        ZStack {
            Atmosphere(intensity: 0.45)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    PosterText(text: "Corner", size: 38)
                    appearanceCard
                    sourceCard
                    runnerLevelCard
                    voiceAuditionDashboard
                    coachLevelCard
                    athleteCard
                    healthCard
                    if StravaClient.isConfigured { stravaCard }
                    intensityCard
                    dataCard
                    privacyCard
                    aboutLinksCard
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
        }
        .foregroundStyle(Theme.textPrimary)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarHidden(true)
        .sheet(isPresented: $showAppleWatchSetup) {
            AppleWatchSetupSheet()
        }
        .onAppear { appleWatch.refresh() }
        .onDisappear { model.persistProfile() }
    }

    /// Matches Health / Strava action rows: ember soft label, theme-safe in light + dark.
    private func cornerLinkButton(_ title: String, url: URL) -> some View {
        Button {
            Haptics.selection()
            openURL(url)
        } label: {
            Text(title)
                .font(Theme.label(14, .bold))
                .foregroundStyle(Theme.emberSoft)
                .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    var appearanceCard: some View {
        HairlineCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(text: "Appearance")
                Text("Follows your iPhone setting by default.")
                    .font(Theme.body(12))
                    .foregroundStyle(Theme.textMuted)

                HStack(spacing: 8) {
                    ForEach(AppearanceMode.allCases) { mode in
                        let on = model.appearanceMode == mode
                        Button {
                            Haptics.selection()
                            withAnimation(Theme.spring) {
                                model.appearanceMode = mode
                            }
                        } label: {
                            Text(mode.title.uppercased())
                                .font(Theme.label(11, .bold))
                                .tracking(0.8)
                                .foregroundStyle(on ? Theme.onAccent : Theme.textPrimary)
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .background {
                                    if on {
                                        Capsule()
                                            .fill(
                                                LinearGradient(
                                                    colors: [Theme.ember, Theme.emberDeep],
                                                    startPoint: .top,
                                                    endPoint: .bottom
                                                )
                                            )
                                    } else {
                                        Capsule()
                                            .fill(Theme.surfaceRaised.opacity(0.55))
                                            .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Appearance \(mode.title)")
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
        }
    }

    var sourceCard: some View {
        HairlineCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Source")

                VStack(spacing: 6) {
                    HStack(spacing: 10) {
                        Image(systemName: "iphone.gen3")
                            .font(.system(size: 16))
                            .foregroundStyle(Theme.ember)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("iPhone & Apple Health")
                                .font(Theme.headline(13, .bold))
                                .foregroundStyle(Theme.textPrimary)
                            Text("GPS pace, cadence & Apple Health active")
                                .font(Theme.body(11))
                                .foregroundStyle(Theme.textMuted)
                        }
                        Spacer()
                        Circle()
                            .fill(Theme.pulse)
                            .frame(width: 6, height: 6)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .rallyRowFill(in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    Button {
                        Haptics.tap()
                        showAppleWatchSetup = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "applewatch.radiowaves.left.and.right")
                                .font(.system(size: 16))
                                .foregroundStyle(appleWatchStatusColor)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Apple Watch")
                                    .font(Theme.headline(13, .bold))
                                    .foregroundStyle(Theme.textPrimary)
                                Text(appleWatchStatusText)
                                    .font(Theme.body(11))
                                    .foregroundStyle(Theme.textMuted)
                            }
                            Spacer()
                            if appleWatch.availability == .checking {
                                ProgressView().tint(Theme.ember)
                            } else {
                                Circle()
                                    .fill(appleWatchStatusColor)
                                    .frame(width: 6, height: 6)
                            }
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Theme.textMuted)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .rallyRowFill(in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Apple Watch, \(appleWatchStatusText)")

                    // Connected BLE sensors
                    ForEach(model.universalBle.connectedDeviceNames, id: \.self) { bleName in
                        HStack(spacing: 10) {
                            Image(systemName: "bolt.horizontal.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(Theme.pulse)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(bleName)
                                    .font(Theme.headline(13, .bold))
                                    .foregroundStyle(Theme.textPrimary)
                                Text("Live telemetry active")
                                    .font(Theme.body(11))
                                    .foregroundStyle(Theme.textMuted)
                            }
                            Spacer()
                            Circle()
                                .fill(Theme.pulse)
                                .frame(width: 6, height: 6)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .rallyRowFill(in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    // Connected Cloud Wearables
                    ForEach(Array(WearableCloudService.shared.connectedProviders), id: \.self) { provider in
                        HStack(spacing: 10) {
                            Image(systemName: "icloud.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(Theme.emberSoft)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(provider)
                                    .font(Theme.headline(13, .bold))
                                    .foregroundStyle(Theme.textPrimary)
                                Text("Readiness & recovery synced")
                                    .font(Theme.body(11))
                                    .foregroundStyle(Theme.textMuted)
                            }
                            Spacer()
                            Circle()
                                .fill(Theme.pulse)
                                .frame(width: 6, height: 6)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .rallyRowFill(in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
        }
    }

    private var appleWatchStatusText: String {
        switch appleWatch.availability {
        case .checking: "Checking connection…"
        case .noPairedWatch: "No paired Watch"
        case .installRequired: "Install R·ALLY on Apple Watch"
        case .ready where appleWatch.isEnabled: "Ready for live run measurements"
        case .ready: "Companion installed · tap to enable"
        case .unavailable: "Unavailable on this iPhone"
        }
    }

    private var appleWatchStatusColor: Color {
        if appleWatch.availability == .ready, appleWatch.isEnabled { return Theme.pulse }
        if appleWatch.availability == .installRequired { return Theme.warn }
        return Theme.textMuted
    }

    var runnerLevelCard: some View {
        HairlineCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Runner Level")
                VStack(spacing: 6) {
                    ForEach(RunnerLevel.allCases, id: \.self) { level in
                        let selected = (model.runnerLevel == level)
                        Button {
                            Haptics.selection()
                            model.runnerLevel = level
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(level.rawValue)
                                        .font(Theme.headline(13, .bold))
                                        .foregroundStyle(Theme.textPrimary)
                                    Text(level.tagline)
                                        .font(Theme.body(11))
                                        .foregroundStyle(Theme.textMuted)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 8)
                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 16))
                                        .foregroundStyle(Theme.ember)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .rallyRowFill(in: RoundedRectangle(cornerRadius: 10, style: .continuous), accent: selected ? Theme.ember : nil)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(selected ? Theme.ember.opacity(0.5) : Color.clear, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    var coachLevelCard: some View {
        HairlineCard {
            CoachLevelPicker()
        }
    }

    var voiceAuditionDashboard: some View {
        HairlineCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionLabel(text: "Coach Voice")
                    Spacer()
                    providerPill
                }

                VStack(spacing: 8) {
                    ForEach(Persona.all) { p in
                        voiceOptionRow(p)
                    }
                }
            }
        }
    }

    private var providerPill: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(CloudTTSService.hasCloudAPI ? Theme.pulse : Theme.emberSoft)
                .frame(width: 5, height: 5)
            Text(CloudTTSService.activeProvider.rawValue.uppercased())
                .font(Theme.label(10, .bold))
                .tracking(0.8)
                .foregroundStyle(CloudTTSService.hasCloudAPI ? Theme.pulse : Theme.emberSoft)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .rallyGlassCapsule(.clear)
    }

    private func voiceOptionRow(_ p: Persona) -> some View {
        let isSelected = model.persona.id == p.id
        let isPlaying = model.speech.isPreviewing && model.speech.previewingVoiceId == p.voiceId

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(p.name)
                        .font(Theme.headline(15, .bold))
                        .foregroundStyle(isSelected ? Theme.ember : Theme.textPrimary)

                    if isSelected {
                        Text("ACTIVE")
                            .font(Theme.label(8, .bold))
                            .tracking(0.8)
                            .foregroundStyle(Theme.pulse)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Theme.pulse.opacity(0.15))
                            .clipShape(Capsule())
                    }
                }
                Text(p.tagline)
                    .font(Theme.label(11, .semibold))
                    .foregroundStyle(Theme.textMuted)
            }

            Spacer()

            // Audition preview button
            Button {
                Haptics.tap()
                if isPlaying {
                    model.speech.stop()
                } else {
                    let previewOpt = CoachVoiceOption(
                        id: p.voiceId,
                        title: p.name,
                        subtitle: p.tagline,
                        vibe: p.archetype,
                        previewText: FallbackLines.preview(persona: p),
                        elevenLabsVoiceId: p.elevenLabsVoiceId
                    )
                    model.speech.preview(voice: previewOpt)
                }
            } label: {
                Image(systemName: isPlaying ? "stop.fill" : "play.fill")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 32, height: 32)
                    .background(isPlaying ? Theme.ember.opacity(0.35) : Theme.surfaceRaised)
                    .foregroundStyle(isPlaying ? Theme.ember : Theme.textPrimary)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(isPlaying ? Theme.ember : Theme.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)

            // Select button
            if !isSelected {
                Button {
                    Haptics.heavy()
                    withAnimation(Theme.spring) {
                        model.selectPersona(p, source: "settings")
                    }
                } label: {
                    Text("USE")
                        .font(Theme.label(11, .bold))
                        .tracking(0.8)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .foregroundStyle(Theme.textPrimary)
                        .rallyGlassCapsule(.interactive)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .rallyRowFill(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(isSelected ? Theme.ember.opacity(0.55) : Color.clear, lineWidth: 1)
        )
    }

    var athleteCard: some View {
        HairlineCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(text: "Athlete")
                TextField("Name", text: Bindable(model).name)
                    .font(Theme.body(16))
                    .padding(12)
                    .rallyRowFill(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                GoalStepper(label: "\(model.age) yrs", onMinus: {
                    model.age = max(14, model.age - 1)
                }, onPlus: {
                    model.age = min(80, model.age + 1)
                })
                weightRow
                HStack {
                    Text("HR Max")
                        .font(Theme.body(14, .medium))
                    Spacer()
                    TextField("auto \(Int(model.hrMax))", value: Bindable(model).hrMaxOverride, format: .number)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .font(Theme.numeric(16, .bold))
                        .frame(width: 80, height: 38)
                }
            }
        }
    }

    private var weightRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Weight")
                    .font(Theme.body(14, .medium))
                Spacer()
                TextField(model.distanceUnit == .mile ? "lb" : "kg", text: weightFieldText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .font(Theme.numeric(16, .bold))
                    .frame(width: 88, height: 38)
                    .onSubmit(commitSettingsWeight)
            }
            Text(model.bodyWeightKg == nil
                 ? "Empty = estimate with 70 kg (154 lb). A device calorie total still overrides."
                 : "Used to estimate run calories. Clear the field to use the 70 kg default. A device calorie total overrides this.")
                .font(Theme.body(11))
                .foregroundStyle(Theme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear(perform: loadSettingsWeight)
        .onChange(of: settingsWeightText) { _, _ in
            commitSettingsWeight()
        }
    }

    private var weightFieldText: Binding<String> {
        Binding(
            get: { settingsWeightText },
            set: { settingsWeightText = $0 }
        )
    }

    private func loadSettingsWeight() {
        guard settingsWeightText.isEmpty else { return }
        guard let kg = model.bodyWeightKg else { return }
        if model.distanceUnit == .mile {
            settingsWeightText = String(format: "%.0f", kg * 2.2046226218)
        } else {
            settingsWeightText = String(format: "%.1f", kg)
        }
    }

    private func commitSettingsWeight() {
        let raw = settingsWeightText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        if raw.isEmpty {
            if model.bodyWeightKg != nil {
                model.bodyWeightKg = nil
            }
            return
        }
        guard let value = Double(raw), value > 0 else { return }
        let kg = model.distanceUnit == .mile ? value / 2.2046226218 : value
        guard (35...250).contains(kg) else { return }
        if model.bodyWeightKg != kg {
            model.bodyWeightKg = kg
        }
    }

    var healthCard: some View {
        HairlineCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Apple Health")
                Button(model.healthAuthorized ? "Health Authorized" : "Authorize Health") {
                    Haptics.tap()
                    Task {
                        _ = await model.authorizeHealth()
                        let n = await model.health.recentWorkouts().count
                        model.nrcWorkoutCount = n
                    }
                }
                .font(Theme.label(14, .bold))
                .foregroundStyle(model.healthAuthorized ? Theme.pulse : Theme.emberSoft)
                .frame(minHeight: 38)
            }
        }
    }

    var stravaCard: some View {
        HairlineCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Strava")
                Button(model.strava.isConnected ? "Disconnect Strava" : "Connect Strava") {
                    if model.strava.isConnected {
                        model.strava.disconnect()
                        RallyAnalytics.stravaDisconnected()
                    } else {
                        Task {
                            do {
                                try await model.strava.connect()
                                RallyAnalytics.stravaConnect(ok: true)
                            } catch {
                                RallyAnalytics.stravaConnect(ok: false)
                            }
                        }
                    }
                }
                .font(Theme.label(14, .bold))
                .foregroundStyle(Theme.emberSoft)
                .frame(minHeight: 38)
            }
        }
    }

    var intensityCard: some View {
        HairlineCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Fade Shout Budget")
                GoalStepper(label: "\(model.sessionCap) shouts", onMinus: {
                    model.sessionCap = max(3, model.sessionCap - 1)
                }, onPlus: {
                    model.sessionCap = min(30, model.sessionCap + 1)
                })
            }
        }
    }

    var dataCard: some View {
        HairlineCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(text: "Data")
                Text("Account sign-in lives on the Profile tab.")
                    .font(Theme.body(12))
                    .foregroundStyle(Theme.textMuted)

                #if DEBUG
                Button {
                    Haptics.selection()
                    AccountController.shared.showWelcomeAgain(using: model)
                } label: {
                    Text("Show welcome again")
                        .font(Theme.label(14, .bold))
                        .foregroundStyle(Theme.emberSoft)
                        .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                #endif
            }
        }
    }

    var privacyCard: some View {
        HairlineCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Privacy")
                cornerLinkButton("Privacy Policy", url: AppLinks.privacy)
            }
        }
    }

    var aboutLinksCard: some View {
        HairlineCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "About")
                cornerLinkButton("Website", url: AppLinks.website)
                cornerLinkButton("Terms of Use", url: AppLinks.terms)
                cornerLinkButton("Support", url: AppLinks.support)
                Text("Privacy, terms, and support are also on the website.")
                    .font(Theme.body(12))
                    .foregroundStyle(Theme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
        }
    }
}
