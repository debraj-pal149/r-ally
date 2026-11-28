import SwiftUI

enum RunCoachAnchorID: Hashable {
    case start
    case coach
    case activityTab
}

/// Global frames for spotlight stand-ins. Updated via preference keys from live chrome.
@Observable
@MainActor
final class RunCoachAnchorStore {
    static let shared = RunCoachAnchorStore()
    var frames: [RunCoachAnchorID: CGRect] = [:]

    func update(_ id: RunCoachAnchorID, frame: CGRect) {
        guard frame.width > 1, frame.height > 1 else { return }
        if frames[id] != frame {
            frames[id] = frame
        }
    }

    func clear() {
        frames.removeAll()
    }
}

private struct RunCoachAnchorKey: PreferenceKey {
    nonisolated(unsafe) static var defaultValue: [RunCoachAnchorID: CGRect] = [:]
    static func reduce(value: inout [RunCoachAnchorID: CGRect], nextValue: () -> [RunCoachAnchorID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

extension View {
    /// Publishes this view's global frame for the Run coach spotlight.
    func runCoachAnchor(_ id: RunCoachAnchorID) -> some View {
        background {
            GeometryReader { geo in
                Color.clear.preference(
                    key: RunCoachAnchorKey.self,
                    value: [id: geo.frame(in: .global)]
                )
            }
        }
        .onPreferenceChange(RunCoachAnchorKey.self) { dict in
            for (key, frame) in dict {
                RunCoachAnchorStore.shared.update(key, frame: frame)
            }
        }
    }
}
