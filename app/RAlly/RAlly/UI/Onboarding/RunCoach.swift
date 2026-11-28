import Foundation

/// Post-setup tip cards on real Home chrome. Armed once when onboarding finishes.
enum RunCoach {
    static let stepKey = "rally.dayCoachStep"

    static var isPending: Bool {
        UserDefaults.standard.bool(forKey: AccountKeys.dayCoachPending)
    }

    static var step: Int {
        UserDefaults.standard.integer(forKey: stepKey)
    }

    static func markPending() {
        UserDefaults.standard.set(true, forKey: AccountKeys.dayCoachPending)
        resetStep()
    }

    static func resetStep() {
        UserDefaults.standard.set(0, forKey: stepKey)
    }

    static func clear() {
        UserDefaults.standard.set(false, forKey: AccountKeys.dayCoachPending)
        resetStep()
    }

    struct Card: Equatable {
        let title: String
        let body: String
        let action: String
        let focus: Focus
        /// Dim strength for this step (0.72–0.82).
        let scrim: Double
        let caret: Caret
    }

    enum Focus: Equatable {
        case start
        case coach
        case activity
    }

    enum Caret: Equatable {
        /// Tip sits above the target; caret points down.
        case down
        /// Tip sits below the target; caret points up.
        case up
    }

    static let cards: [Card] = [
        Card(
            title: "You're ready.",
            body: "Hit start and get moving. Your coach keeps you updated, and gives you a push when you slow down.",
            action: "Got it",
            focus: .start,
            scrim: 0.72,
            caret: .down
        ),
        Card(
            title: "Who's in your ear?",
            body: "Not just one coach. Pick the voice that pushes you to keep moving.",
            action: "Next",
            focus: .coach,
            scrim: 0.82,
            caret: .up
        ),
        Card(
            title: "Keep the proof.",
            body: "When you're done, your run lives under Activity.",
            action: "Let's go",
            focus: .activity,
            scrim: 0.72,
            caret: .down
        ),
    ]

    static var current: Card? {
        guard isPending, step >= 0, step < cards.count else { return nil }
        return cards[step]
    }

    static var hidesStart: Bool { isPending && step == 0 }
    static var hidesCoach: Bool { isPending && step == 1 }
    static var hidesActivityTab: Bool { isPending && step == 2 }
}
