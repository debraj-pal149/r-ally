import Foundation

/// Sideline coach timing. Speech-duration-aware: never stack lines on estimated WPM.
enum CoachRhythm {
    /// After real speech finish (AVSpeech / booth drain), wait this long before another shout.
    static let breathGapSec: Double = 1.5

    /// Keep-going while holding pace (hellfire presence without spam).
    static let keepGoingSec: Double = 40

    /// Tips / jokes / health while cruising. Frequent enough to feel present,
    /// still separated from any other line by the engagement gap.
    static let engagementSec: Double = 60
    /// No engagement in the opening stretch.
    static let engagementWarmupSec: Double = 75
    /// Never stack engagement on top of another recent line.
    static let engagementMinGapAfterAnyLineSec: Double = 45

    /// Rest nag while stopped (escalation window).
    static let restNagSec: Double = 12

    /// After this many rest nags in one stop episode, slow down (plateau. Not an alarm clock).
    static let restNagEscalateMax: Int = 4
    static let restNagPlateauSec: Double = 22

    static let fadeRefractorySec: Double = 35
    static let paceSlipRefractorySec: Double = 30
    static let followUpRefractorySec: Double = 12

    static func restInterval(afterNagCount n: Int) -> Double {
        n < restNagEscalateMax ? restNagSec : restNagPlateauSec
    }
}

/// How often the live coach speaks. Full is the current cadence.
enum CoachLevel: String, CaseIterable, Identifiable, Sendable {
    static let defaultsKey = "athlete.coachLevel"

    case off
    case half
    case full

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: "Off"
        case .half: "Half"
        case .full: "Full"
        }
    }

    var percentLabel: String {
        switch self {
        case .off: "0%"
        case .half: "50%"
        case .full: "100%"
        }
    }

    var caption: String {
        switch self {
        case .off: "Distance splits only. The coach stays quiet between them."
        case .half: "About half as often as Full. Splits still every unit."
        case .full: "Current coaching. Pep talks, tips, and split callouts."
        }
    }

    /// Half doubles the speaking gaps. Off does not use this scale.
    var gapScale: Double {
        self == .half ? 2 : 1
    }

    var coachingEnabled: Bool { self != .off }

    static func load(defaults: UserDefaults = .standard) -> CoachLevel {
        guard let raw = defaults.string(forKey: defaultsKey),
              let level = CoachLevel(rawValue: raw) else { return .full }
        return level
    }

    func save(defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.defaultsKey)
    }
}
