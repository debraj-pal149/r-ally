import SwiftUI

struct CoachReportShareCard: View {
    var record: WorkoutSessionRecord
    var report: CoachFieldReport
    var persona: Persona

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    RallyBrandMark(height: 18)
                    Text("YOUR SHARE STORY")
                        .font(Theme.label(10, .bold))
                        .tracking(2.0)
                        .foregroundStyle(Theme.emberSoft)
                }
                Spacer()
                Image(systemName: "rectangle.portrait.and.arrow.right")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Theme.ember)
            }

            Divider().overlay(Theme.hairline)

            Text(Formatters.km(record.distanceM))
                .font(Theme.display(46))
                .foregroundStyle(Theme.textPrimary)
                .minimumScaleFactor(0.8)
                .lineLimit(1)

            HStack(spacing: 24) {
                previewMetric("TIME", Formatters.clock(record.durationSec))
                previewMetric("AVG PACE", paceText)
            }

            Text(report.headline.uppercased())
                .font(Theme.headline(17, .bold))
                .foregroundStyle(Theme.emberSoft)
                .lineLimit(2)

            HStack {
                Text("COACHED BY \(persona.name.uppercased())")
                    .font(Theme.label(9, .bold))
                    .tracking(1.5)
                    .foregroundStyle(Theme.textMuted)
                Spacer()
                Text("4K STORY + CAPTION")
                    .font(Theme.label(9))
                    .foregroundStyle(Theme.textMuted)
            }
        }
        .padding(20)
        .background(
            ZStack {
                Theme.surface
                Atmosphere(intensity: 0.4)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 1)
        )
    }

    private var paceText: String {
        record.distanceM > 0 ? Formatters.pace(record.durationSec / (record.distanceM / 1_000)) : "—"
    }

    private func previewMetric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(Theme.label(9)).foregroundStyle(Theme.textMuted)
            Text(value).font(Theme.display(22)).foregroundStyle(Theme.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
