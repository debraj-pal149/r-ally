import SwiftUI
import MapKit
import CoreLocation
import CoreImage

#if canImport(UIKit)
import UIKit
#endif

enum ShareStoryTheme: String {
    case light, dark

    static func forColorScheme(_ colorScheme: ColorScheme) -> Self {
        colorScheme == .dark ? .dark : .light
    }
}

enum ShareStoryCopy {
    static func message(
        record: WorkoutSessionRecord,
        report: CoachFieldReport,
        persona: Persona,
        unit: DistanceUnit = .detect()
    ) -> String {
        let distance = Formatters.distance(record.distanceM, unit: unit)
        let unitDistanceM = unit == .mile ? 1_609.344 : 1_000
        let pace = record.distanceM > 0
            ? Formatters.pace(record.durationSec / (record.distanceM / unitDistanceM))
            : "-"
        return """
        \(distance) \(unit.plural) ran with R·ALLY.
        Time \(Formatters.clock(record.durationSec)) · Pace \(pace)/\(unit.shortLabel) · \(Int(record.activeEnergyKcal.rounded())) kcal

        “\(report.coachQuote)”
        \(persona.name), R·ALLY coach · Grade \(report.athleteGrade)

        The run is in the book. #RALLY
        """
    }
}

struct ShareStoryCard: View {
    let record: WorkoutSessionRecord
    let report: CoachFieldReport
    let persona: Persona
    let theme: ShareStoryTheme
    let mapArtwork: UIImage?
    let locationLabel: String?

    private let size = CGSize(width: 1_080, height: 1_920)
    private var pace: String {
        record.distanceM > 0 ? Formatters.pace(record.durationSec / (record.distanceM / 1_000)) : "—"
    }
    private var distanceParts: (whole: String, decimal: String) {
        let pieces = Formatters.km(record.distanceM).split(separator: ".", maxSplits: 1).map(String.init)
        return (pieces.first ?? "0", pieces.count > 1 ? ".\(pieces[1])" : "")
    }

    var body: some View {
        Group {
            if theme == .light { lightReceipt } else { darkPoster }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .environment(\.colorScheme, theme == .light ? .light : .dark)
    }

    private var lightReceipt: some View {
        ZStack {
            Theme.shareReceiptInk
            VStack(alignment: .leading, spacing: 0) {
                lightHeader
                Rectangle().fill(Theme.shareReceiptInk).frame(height: 7).padding(.top, 50)
                Text(Formatters.km(record.distanceM))
                    .font(.system(size: 202, weight: .black).width(.compressed))
                    .tracking(-10).foregroundStyle(Theme.shareCrimson)
                    .minimumScaleFactor(0.72).lineLimit(1).padding(.top, 76)
                Text("KM / \(record.activity.title.uppercased())")
                    .font(.system(size: 31, weight: .black).width(.condensed)).tracking(7)
                    .foregroundStyle(Theme.shareReceiptInk)
                DashedRule(color: Theme.shareReceiptInk).frame(height: 4).padding(.top, 74)
                lightMetrics.padding(.top, 60)
                routePanel.frame(height: 410).padding(.top, 36)
                Text("“\(report.coachQuote)”")
                    .font(.system(size: 49, weight: .black, design: .serif))
                    .tracking(-1.4).foregroundStyle(Theme.shareReceiptInk)
                    .lineLimit(3).minimumScaleFactor(0.66).padding(.top, 56)
                Text("COACH: \(persona.name.uppercased())")
                    .font(.system(size: 22, weight: .medium).width(.condensed)).tracking(6)
                    .foregroundStyle(Theme.shareReceiptInk).padding(.top, 22)
                Spacer(minLength: 24)
                BarcodeFooter(color: Theme.shareReceiptInk).frame(height: 84)
            }
            .padding(.horizontal, 80).padding(.top, 82).padding(.bottom, 42)
            .background(Theme.shareReceiptPaper)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous)).padding(7)
        }
    }

    private var lightHeader: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 20) {
                Text("R·ALLY").font(.system(size: 46, weight: .black).width(.expanded)).tracking(6)
                Text(record.startedAt.formatted(date: .abbreviated, time: .shortened).uppercased())
                    .font(.system(size: 20, weight: .bold).width(.condensed)).tracking(3)
            }
            .foregroundStyle(Theme.shareReceiptInk)
            Spacer()
            VStack(alignment: .leading, spacing: -2) {
                Text("EARNED").font(.system(size: 28, weight: .black).width(.condensed)).tracking(2)
                Text(CoachGrade.normalized(report.athleteGrade))
                    .font(.system(size: 32, weight: .black).width(.condensed))
            }
            .foregroundStyle(Theme.shareCrimson)
            .padding(.horizontal, 24).padding(.vertical, 18)
            .overlay(Rectangle().stroke(Theme.shareCrimson, lineWidth: 7)).rotationEffect(.degrees(5))
        }
    }

    private var lightMetrics: some View {
        VStack(spacing: 26) {
            receiptRow("ACTIVE TIME", Formatters.clock(record.durationSec))
            receiptRow("AVG PACE", "\(pace) /KM")
            receiptRow("ENERGY", "\(Int(record.activeEnergyKcal.rounded())) KCAL")
            receiptRow("RALLIES ANSWERED", String(format: "%02d", record.rallyCount))
        }
    }

    private func receiptRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).tracking(1.5)
            Spacer()
            Text(value).fontWeight(.black)
        }
        .font(.system(size: 29, weight: .medium, design: .monospaced).width(.condensed))
        .foregroundStyle(Theme.shareReceiptInk)
    }

    private var routePanel: some View {
        ZStack {
            Theme.shareReceiptRoutePanel
            if let mapArtwork {
                Image(uiImage: mapArtwork).resizable().scaledToFill()
                Theme.shareMapLightOverlay
                if let locationLabel {
                    Text(locationLabel.uppercased())
                        .font(.system(size: 18, weight: .black).width(.condensed)).tracking(4)
                        .foregroundStyle(Theme.shareReceiptInk.opacity(0.70))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(28)
                }
            } else {
                ShareRouteShape(coordinates: record.routeCoordinates)
                    .stroke(Theme.shareReceiptInk, style: StrokeStyle(lineWidth: 18, lineCap: .round, lineJoin: .round))
                    .padding(.horizontal, 75).padding(.vertical, 74)
            }
        }
    }

    private var darkPoster: some View {
        ZStack {
            LinearGradient(
                colors: [Theme.shareDarkCanvas, Theme.shareDarkCanvas, Theme.shareDarkCanvasWarm],
                startPoint: .top, endPoint: .bottomTrailing
            )
            ShareGrain()
            Circle().stroke(Theme.shareCrimson.opacity(0.9), lineWidth: 205)
                .frame(width: 1_000, height: 1_000).offset(x: 475, y: -520)
            VStack(alignment: .leading, spacing: 0) {
                darkHeader
                darkRoute.frame(height: 430).padding(.top, 72)
                darkDistance.padding(.top, 22)
                Rectangle().fill(Theme.shareDarkHairline).frame(height: 2).padding(.top, 70)
                darkMetrics.padding(.top, 56)
                Text("“\(report.coachQuote)”")
                    .font(.system(size: 49, weight: .black).width(.condensed))
                    .tracking(-1).foregroundStyle(Theme.shareDarkText)
                    .lineLimit(3).minimumScaleFactor(0.66).padding(.top, 76)
                Text("COACH: \(persona.name.uppercased())")
                    .font(.system(size: 20, weight: .black).width(.condensed)).tracking(5)
                    .foregroundStyle(Theme.shareRoutePink).padding(.top, 24)
                Spacer(minLength: 22)
                HStack {
                    Text("RUN WITH R·ALLY")
                    Spacer()
                    Text("R·ALLY")
                }
                .font(.system(size: 18, weight: .black).width(.condensed)).tracking(4)
                .foregroundStyle(Theme.shareDarkMuted)
            }
            .padding(.horizontal, 80).padding(.top, 88).padding(.bottom, 68)
        }
    }

    private var darkHeader: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 20) {
                Text("R·ALLY").font(.system(size: 47, weight: .black).width(.expanded)).tracking(6)
                    .foregroundStyle(Theme.shareDarkText)
                Text("RUN REPORT · \(record.startedAt.formatted(date: .abbreviated, time: .shortened).uppercased())")
                    .font(.system(size: 20, weight: .black).width(.condensed)).tracking(5)
                    .foregroundStyle(Theme.shareRoutePink).lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer()
            Text(CoachGrade.normalized(report.athleteGrade))
                .font(.system(size: 52, weight: .black).width(.condensed)).foregroundStyle(Theme.shareDarkText)
                .frame(width: 136, height: 136)
                .overlay(Rectangle().stroke(Theme.shareDarkHairline, lineWidth: 4))
        }
    }

    private var darkRoute: some View {
        ZStack(alignment: .topLeading) {
            if let mapArtwork {
                Image(uiImage: mapArtwork)
                    .resizable().scaledToFill()
                    .opacity(0.94)
                    .mask(
                        RadialGradient(
                            colors: [.white, .white.opacity(0.92), .clear],
                            center: .center,
                            startRadius: 95,
                            endRadius: 520
                        )
                    )
                Theme.shareMapDarkOverlay
                    .mask(
                        RadialGradient(
                            colors: [.white.opacity(0.22), .clear],
                            center: .center,
                            startRadius: 80,
                            endRadius: 500
                        )
                    )
                if let locationLabel {
                    Text(locationLabel.uppercased())
                        .font(.system(size: 18, weight: .black).width(.condensed)).tracking(4)
                        .foregroundStyle(Theme.shareDarkMuted)
                        .padding(.leading, 18).padding(.top, 8)
                }
            } else {
                ShareRouteShape(coordinates: record.routeCoordinates)
                    .stroke(Theme.shareRoutePink, style: StrokeStyle(lineWidth: 22, lineCap: .round, lineJoin: .round))
                    .shadow(color: Theme.shareCrimson.opacity(0.5), radius: 28)
                    .padding(.horizontal, 65).padding(.vertical, 45)
            }
        }
        .clipped()
    }

    private var darkDistance: some View {
        VStack(alignment: .leading, spacing: -2) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(distanceParts.whole).foregroundStyle(Theme.shareDarkText)
                Text(distanceParts.decimal).foregroundStyle(Theme.shareRoutePink)
            }
            .font(.system(size: 198, weight: .black).width(.compressed)).tracking(-10)
            .lineLimit(1).minimumScaleFactor(0.68)
            Text("KILOMETRES")
                .font(.system(size: 24, weight: .black).width(.condensed)).tracking(7)
                .foregroundStyle(Theme.shareDarkText)
        }
    }

    private var darkMetrics: some View {
        HStack(spacing: 26) {
            darkMetric(Formatters.clock(record.durationSec), "TIME")
            darkMetric(pace, "AVG PACE")
            darkMetric("\(Int(record.activeEnergyKcal.rounded()))", "KCAL")
        }
    }

    private func darkMetric(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(value).font(.system(size: 51, weight: .black).width(.condensed))
                .lineLimit(1).minimumScaleFactor(0.68)
            Text(label).font(.system(size: 18, weight: .medium).width(.condensed)).tracking(5)
                .foregroundStyle(Theme.shareDarkMuted)
        }
        .foregroundStyle(Theme.shareDarkText).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ShareRouteShape: Shape {
    let coordinates: [GPSBreadcrumb]

    func path(in rect: CGRect) -> Path {
        let points = normalizedPoints(in: rect)
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        for index in 1..<points.count {
            let previous = points[index - 1]
            let current = points[index]
            let midpoint = CGPoint(x: (previous.x + current.x) / 2, y: (previous.y + current.y) / 2)
            path.addQuadCurve(to: midpoint, control: previous)
            if index == points.count - 1 { path.addQuadCurve(to: current, control: current) }
        }
        return path
    }

    private func normalizedPoints(in rect: CGRect) -> [CGPoint] {
        guard coordinates.count >= 2 else {
            return [
                CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.78),
                CGPoint(x: rect.minX + rect.width * 0.22, y: rect.minY + rect.height * 0.44),
                CGPoint(x: rect.minX + rect.width * 0.48, y: rect.minY + rect.height * 0.36),
                CGPoint(x: rect.minX + rect.width * 0.70, y: rect.minY + rect.height * 0.62),
                CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.42),
            ]
        }
        let stride = max(1, coordinates.count / 80)
        let sampled = coordinates.enumerated().filter { $0.offset % stride == 0 }.map(\.element)
        let minLat = sampled.map(\.latitude).min() ?? 0
        let maxLat = sampled.map(\.latitude).max() ?? 1
        let minLon = sampled.map(\.longitude).min() ?? 0
        let maxLon = sampled.map(\.longitude).max() ?? 1
        let latSpan = max(maxLat - minLat, 0.000_001)
        let lonSpan = max(maxLon - minLon, 0.000_001)
        return sampled.map {
            CGPoint(
                x: rect.minX + (($0.longitude - minLon) / lonSpan) * rect.width,
                y: rect.maxY - (($0.latitude - minLat) / latSpan) * rect.height
            )
        }
    }
}

private struct DashedRule: View {
    let color: Color
    var body: some View {
        Rectangle().stroke(style: StrokeStyle(lineWidth: 4, dash: [18, 14])).foregroundStyle(color)
    }
}

private struct BarcodeFooter: View {
    let color: Color
    var body: some View {
        Canvas { context, size in
            for index in 0..<58 {
                let x = CGFloat(index) * size.width / 58
                let width: CGFloat = index.isMultiple(of: 5) ? 7 : (index.isMultiple(of: 2) ? 4 : 2)
                let height = size.height * (index.isMultiple(of: 3) ? 1 : 0.72)
                context.fill(Path(CGRect(x: x, y: 0, width: width, height: height)), with: .color(color))
            }
        }
    }
}

private struct ShareGrain: View {
    var body: some View {
        Canvas { context, size in
            for index in 0..<420 {
                let x = CGFloat((index * 71) % 421) / 421 * size.width
                let y = CGFloat((index * 137) % 419) / 419 * size.height
                let d = CGFloat(2 + (index % 4))
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: d, height: d)), with: .color(Theme.shareGrain))
            }
        }
    }
}

enum ShareStoryRenderer {
    static let logicalSize = CGSize(width: 1_080, height: 1_920)
    static let outputScale: CGFloat = 2
    static var pixelSize: CGSize {
        CGSize(width: logicalSize.width * outputScale, height: logicalSize.height * outputScale)
    }

    @MainActor
    static func renderImage(
        record: WorkoutSessionRecord,
        report: CoachFieldReport,
        persona: Persona,
        theme: ShareStoryTheme
    ) async -> UIImage? {
        let coordinates = record.routeCoordinates
        async let mapArtworkTask = ShareMapArtworkRenderer.render(
            coordinates: coordinates,
            size: CGSize(width: 920, height: 430),
            theme: theme
        )
        async let locationLabelTask = ShareMapArtworkRenderer.broadLocationLabel(
            coordinates: coordinates
        )
        let (mapArtwork, locationLabel) = await (mapArtworkTask, locationLabelTask)
        let renderer = ImageRenderer(
            content: ShareStoryCard(
                record: record,
                report: report,
                persona: persona,
                theme: theme,
                mapArtwork: mapArtwork,
                locationLabel: locationLabel
            )
        )
        renderer.scale = outputScale
        renderer.proposedSize = ProposedViewSize(logicalSize)
        renderer.isOpaque = true
        return renderer.uiImage
    }
}

private enum ShareMapArtworkRenderer {
    static func render(
        coordinates: [GPSBreadcrumb],
        size: CGSize,
        theme: ShareStoryTheme
    ) async -> UIImage? {
        guard coordinates.count >= 2 else { return nil }
        let route = coordinates.map {
            CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
        }
        var mapRect = MKMapRect.null
        route.forEach {
            let point = MKMapPoint($0)
            mapRect = mapRect.union(MKMapRect(x: point.x, y: point.y, width: 1, height: 1))
        }
        let minimumSpan = 900.0
        if mapRect.width < minimumSpan {
            mapRect = mapRect.insetBy(dx: -(minimumSpan - mapRect.width) / 2, dy: 0)
        }
        if mapRect.height < minimumSpan {
            mapRect = mapRect.insetBy(dx: 0, dy: -(minimumSpan - mapRect.height) / 2)
        }
        mapRect = mapRect.insetBy(dx: -mapRect.width * 0.18, dy: -mapRect.height * 0.24)

        let options = MKMapSnapshotter.Options()
        options.mapRect = mapRect
        options.size = size
        options.scale = ShareStoryRenderer.outputScale
        options.mapType = .mutedStandard
        options.showsBuildings = false
        options.pointOfInterestFilter = .excludingAll
        options.traitCollection = UITraitCollection(userInterfaceStyle: theme == .dark ? .dark : .light)

        do {
            let snapshot = try await MKMapSnapshotter(options: options).start()
            return drawIntensityRoute(
                snapshot: snapshot,
                breadcrumbs: coordinates,
                theme: theme
            )
        } catch {
            return nil
        }
    }

    static func broadLocationLabel(coordinates: [GPSBreadcrumb]) async -> String? {
        guard let midpoint = coordinates.dropFirst(coordinates.count / 2).first else { return nil }
        let location = CLLocation(latitude: midpoint.latitude, longitude: midpoint.longitude)
        guard let placemark = try? await CLGeocoder().reverseGeocodeLocation(location).first else { return nil }
        if let locality = placemark.locality, let area = placemark.administrativeArea, locality != area {
            return "\(locality) · \(area)"
        }
        return placemark.locality ?? placemark.administrativeArea ?? placemark.country
    }

    private static func drawIntensityRoute(
        snapshot: MKMapSnapshotter.Snapshot,
        breadcrumbs: [GPSBreadcrumb],
        theme: ShareStoryTheme
    ) -> UIImage {
        let base = monochrome(snapshot.image, theme: theme)
        let paces = breadcrumbs.map(\.paceSecPerKm).filter { $0.isFinite && $0 > 0 }
        let median = paces.sorted().dropFirst(paces.count / 2).first
        let format = UIGraphicsImageRendererFormat()
        format.scale = base.scale
        return UIGraphicsImageRenderer(size: base.size, format: format).image { _ in
            base.draw(at: .zero)
            guard breadcrumbs.count >= 2 else { return }

            let halo = UIBezierPath()
            halo.lineWidth = 18
            halo.lineCapStyle = .round
            halo.lineJoinStyle = .round
            halo.move(to: snapshot.point(for: CLLocationCoordinate2D(
                latitude: breadcrumbs[0].latitude,
                longitude: breadcrumbs[0].longitude
            )))
            breadcrumbs.dropFirst().forEach {
                halo.addLine(to: snapshot.point(for: CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)))
            }
            UIColor(theme == .dark ? Theme.shareDarkCanvas : Theme.shareReceiptPaper)
                .withAlphaComponent(0.72).setStroke()
            halo.stroke()

            for index in 1..<breadcrumbs.count {
                let previous = breadcrumbs[index - 1]
                let current = breadcrumbs[index]
                let segment = UIBezierPath()
                segment.lineWidth = 11
                segment.lineCapStyle = .round
                segment.move(to: snapshot.point(for: CLLocationCoordinate2D(
                    latitude: previous.latitude, longitude: previous.longitude
                )))
                segment.addLine(to: snapshot.point(for: CLLocationCoordinate2D(
                    latitude: current.latitude, longitude: current.longitude
                )))
                UIColor(intensityColor(pace: current.paceSecPerKm, median: median)).setStroke()
                segment.stroke()
            }

            marker(at: breadcrumbs.first!, in: snapshot, color: UIColor(Theme.shareIntensityFast), radius: 8)
            marker(at: breadcrumbs.last!, in: snapshot, color: UIColor(Theme.shareIntensityHard), radius: 10)
        }
    }

    private static func intensityColor(pace: Double, median: Double?) -> Color {
        guard let median, pace.isFinite, pace > 0 else { return Theme.shareRoutePink }
        if pace <= median * 0.94 { return Theme.shareIntensityFast }
        if pace >= median * 1.08 { return Theme.shareIntensityHard }
        return Theme.shareIntensitySteady
    }

    private static func marker(
        at breadcrumb: GPSBreadcrumb,
        in snapshot: MKMapSnapshotter.Snapshot,
        color: UIColor,
        radius: CGFloat
    ) {
        let point = snapshot.point(for: CLLocationCoordinate2D(
            latitude: breadcrumb.latitude, longitude: breadcrumb.longitude
        ))
        color.setFill()
        UIBezierPath(ovalIn: CGRect(
            x: point.x - radius, y: point.y - radius,
            width: radius * 2, height: radius * 2
        )).fill()
    }

    private static func monochrome(_ image: UIImage, theme: ShareStoryTheme) -> UIImage {
        guard let input = CIImage(image: image),
              let output = CIFilter(
                name: "CIColorControls",
                parameters: [
                    kCIInputImageKey: input,
                    kCIInputSaturationKey: 0.06,
                    kCIInputContrastKey: theme == .dark ? 1.52 : 1.15,
                    kCIInputBrightnessKey: theme == .dark ? 0.07 : 0.04,
                ]
              )?.outputImage,
              let cgImage = CIContext(options: nil).createCGImage(output, from: output.extent)
        else { return image }
        return UIImage(cgImage: cgImage, scale: image.scale, orientation: image.imageOrientation)
    }
}
