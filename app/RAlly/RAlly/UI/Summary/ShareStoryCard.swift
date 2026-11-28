import SwiftUI
import MapKit
import CoreLocation

#if canImport(UIKit)
import UIKit
#endif

enum ShareStoryTheme {
    case day, night

    static func forRun(startedAt: Date, calendar: Calendar = .current) -> Self {
        (6..<18).contains(calendar.component(.hour, from: startedAt)) ? .day : .night
    }
}

enum ShareStoryCopy {
    static func message(record: WorkoutSessionRecord, report: CoachFieldReport, persona: Persona) -> String {
        let pace = record.distanceM > 0 ? Formatters.pace(record.durationSec / (record.distanceM / 1_000)) : "—"
        return """
        \(Formatters.km(record.distanceM)) done with R·ALLY 🏃
        \(Formatters.clock(record.durationSec)) · \(pace) /km

        \(report.headline)
        Coached by \(persona.name).

        #RallyRun
        """
    }
}

/// Focused 9:16 artwork containing only details readable at social-feed size.
struct ShareStoryCard: View {
    let record: WorkoutSessionRecord
    let report: CoachFieldReport
    let persona: Persona
    let mapImage: UIImage?

    private let size = CGSize(width: 1_080, height: 1_920)
    private var theme: ShareStoryTheme { .forRun(startedAt: record.startedAt) }
    private var pace: String {
        record.distanceM > 0 ? Formatters.pace(record.durationSec / (record.distanceM / 1_000)) : "—"
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: theme == .day
                    ? [Theme.shareDayTop, Theme.shareDayBottom]
                    : [Theme.shareNightTop, Theme.shareNightBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            decorativeRings
            VStack(alignment: .leading, spacing: 0) {
                header
                route.padding(.top, 72)
                distance.padding(.top, 62)
                metrics.padding(.top, 44)
                Text(report.headline.uppercased())
                    .font(.system(size: 42, weight: .black, design: .rounded))
                    .tracking(-0.6)
                    .foregroundStyle(Theme.shareText)
                    .lineLimit(2)
                    .minimumScaleFactor(0.76)
                    .padding(.top, 54)
                Spacer(minLength: 44)
                footer
            }
            .padding(.horizontal, 72)
            .padding(.top, 82)
            .padding(.bottom, 68)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    private var decorativeRings: some View {
        ZStack {
            Circle().stroke(Theme.shareHairline, lineWidth: 130)
                .frame(width: 900, height: 900).offset(x: 610, y: -680)
            Circle().stroke(Theme.shareHairline.opacity(0.35), lineWidth: 2)
                .frame(width: 1_180, height: 1_180).offset(x: -720, y: 850)
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            RallyBrandMark(height: 52, showsBackdrop: false)
            Spacer()
            VStack(alignment: .trailing, spacing: 8) {
                Text("RUN COMPLETE")
                    .font(.system(size: 18, weight: .black, design: .rounded)).tracking(3.2)
                Text(record.startedAt.formatted(date: .abbreviated, time: .shortened).uppercased())
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.shareTextSecondary)
            }
        }
        .foregroundStyle(Theme.shareText)
    }

    private var route: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 44, style: .continuous).fill(Theme.shareSurface)
            if let mapImage {
                Image(uiImage: mapImage).resizable().scaledToFill()
            } else {
                VStack(spacing: 22) {
                    Image(systemName: "figure.run").font(.system(size: 96, weight: .bold))
                    Text("MILES IN THE BOOK")
                        .font(.system(size: 20, weight: .black, design: .rounded)).tracking(4)
                }
                .foregroundStyle(Theme.shareTextSecondary)
            }
        }
        .frame(height: 590)
        .clipShape(RoundedRectangle(cornerRadius: 44, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 44, style: .continuous).stroke(Theme.shareHairline, lineWidth: 2))
    }

    private var distance: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Formatters.km(record.distanceM))
                .font(.system(size: 196, weight: .black, design: .rounded)).tracking(-12)
                .minimumScaleFactor(0.66).lineLimit(1)
            Text("KILOMETRES")
                .font(.system(size: 22, weight: .black, design: .rounded)).tracking(6)
                .foregroundStyle(Theme.shareTextSecondary)
        }
        .foregroundStyle(Theme.shareText)
    }

    private var metrics: some View {
        HStack(spacing: 18) {
            metric(Formatters.clock(record.durationSec), "TIME")
            metric(pace, "AVG PACE / KM")
        }
    }

    private func metric(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(value).font(.system(size: 50, weight: .black, design: .rounded))
                .minimumScaleFactor(0.7).lineLimit(1)
            Text(label).font(.system(size: 15, weight: .black, design: .rounded)).tracking(2.5)
                .foregroundStyle(Theme.shareTextSecondary)
        }
        .padding(28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.shareSurface, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).stroke(Theme.shareHairline, lineWidth: 2))
        .foregroundStyle(Theme.shareText)
    }

    private var footer: some View {
        HStack {
            Text("COACHED BY \(persona.name.uppercased())")
            Spacer()
            Text("RUN WITH R·ALLY")
        }
        .font(.system(size: 16, weight: .black, design: .rounded)).tracking(2.2)
        .foregroundStyle(Theme.shareTextSecondary)
    }
}

enum ShareStoryRenderer {
    static let logicalSize = CGSize(width: 1_080, height: 1_920)
    static let outputScale: CGFloat = 2
    static var pixelSize: CGSize {
        CGSize(width: logicalSize.width * outputScale, height: logicalSize.height * outputScale)
    }

    @MainActor
    static func renderImage(record: WorkoutSessionRecord, report: CoachFieldReport, persona: Persona) async -> UIImage? {
        let theme = ShareStoryTheme.forRun(startedAt: record.startedAt)
        let map = await snapshotMap(coordinates: record.routeCoordinates, size: CGSize(width: 936, height: 590), theme: theme)
        let renderer = ImageRenderer(content: ShareStoryCard(record: record, report: report, persona: persona, mapImage: map))
        renderer.scale = outputScale
        #if os(iOS)
        renderer.proposedSize = ProposedViewSize(logicalSize)
        #endif
        return renderer.uiImage
    }

    private static func snapshotMap(coordinates: [GPSBreadcrumb], size: CGSize, theme: ShareStoryTheme) async -> UIImage? {
        guard coordinates.count >= 2 else { return nil }
        let coordinates = coordinates.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        var rect = MKMapRect.null
        for coordinate in coordinates {
            let point = MKMapPoint(coordinate)
            rect = rect.union(MKMapRect(x: point.x, y: point.y, width: 1, height: 1))
        }
        rect = rect.insetBy(dx: -rect.size.width * 0.18, dy: -rect.size.height * 0.18)
        let options = MKMapSnapshotter.Options()
        options.mapRect = rect
        options.size = size
        options.scale = outputScale
        options.showsBuildings = false
        #if os(iOS)
        options.traitCollection = UITraitCollection(userInterfaceStyle: theme == .day ? .light : .dark)
        #endif
        do {
            return drawRoute(on: try await MKMapSnapshotter(options: options).start(), coordinates: coordinates)
        } catch {
            return nil
        }
    }

    private static func drawRoute(on snapshot: MKMapSnapshotter.Snapshot, coordinates: [CLLocationCoordinate2D]) -> UIImage {
        let image = snapshot.image
        #if os(iOS)
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(at: .zero)
            let path = UIBezierPath()
            path.lineWidth = 10
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.move(to: snapshot.point(for: coordinates[0]))
            coordinates.dropFirst().forEach { path.addLine(to: snapshot.point(for: $0)) }
            UIColor(Theme.ember).setStroke()
            path.stroke()
            let start = snapshot.point(for: coordinates[0])
            let finish = snapshot.point(for: coordinates[coordinates.count - 1])
            UIColor(Theme.shareText).setFill()
            UIBezierPath(ovalIn: CGRect(x: start.x - 9, y: start.y - 9, width: 18, height: 18)).fill()
            UIColor(Theme.ember).setFill()
            UIBezierPath(ovalIn: CGRect(x: finish.x - 11, y: finish.y - 11, width: 22, height: 22)).fill()
        }
        #else
        return image
        #endif
    }
}
