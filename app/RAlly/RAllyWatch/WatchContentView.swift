import SwiftUI

struct WatchContentView: View {
    @StateObject private var workout = WatchWorkoutManager.shared

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: workout.isLive ? "figure.run.circle.fill" : "figure.run.circle")
                .font(.system(size: 38))
                .foregroundStyle(workout.isLive ? WatchTheme.success : WatchTheme.accent)

            Text(workout.isLive ? "R·ALLY is live" : "Ready for R·ALLY")
                .font(.headline)
                .foregroundStyle(WatchTheme.textPrimary)

            Text(workout.isLive ? "Keep R·ALLY open on your iPhone." : "Start your run from R·ALLY on iPhone.")
                .font(.footnote)
                .foregroundStyle(WatchTheme.textSecondary)
                .multilineTextAlignment(.center)

            if workout.isLive {
                Text(elapsedText)
                    .font(.title3.monospacedDigit())
                    .padding(.top, 2)
            }
        }
        .padding()
    }

    private var elapsedText: String {
        let total = max(0, Int(workout.elapsed))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
