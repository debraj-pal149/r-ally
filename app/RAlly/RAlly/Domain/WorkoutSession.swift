import Foundation
import SwiftData

@Model
final class WorkoutSessionRecord {
    var id: UUID
    var startedAt: Date
    var endedAt: Date
    var activityRaw: String
    var durationSec: Double
    var distanceM: Double
    var avgHR: Double?
    var rallyCount: Int
    var outputSpark: [Double]
    var personaRaw: String
    var finishedAfterCritical: Bool

    // Enhanced Analytics Properties
    var elevationGainM: Double = 0
    var elevationLossM: Double = 0
    var movingDurationSec: Double = 0
    var gapAveragePaceSecPerKm: Double?
    var splitsData: Data?
    var hrZonesData: Data?
    var routeCoordinatesData: Data?
    var personalBestsData: Data?

    /// Kilocalories burned. Device value when available, otherwise Minetti estimate.
    var activeEnergyKcal: Double = 0

    // Coach's Field Report data
    var reportHeadline: String?
    var reportDebrief: String?
    var reportQuote: String?
    var reportGrade: String?

    /// Sync metadata. Soft-delete keeps the row for history until hard erase.
    var updatedAt: Date = Date()
    var deletedAt: Date?
    var ownerUid: String?

    @Relationship(deleteRule: .cascade)
    var rallies: [RallyMomentRecord] = []

    init(
        id: UUID = UUID(),
        startedAt: Date,
        endedAt: Date,
        activityRaw: String,
        durationSec: Double,
        distanceM: Double,
        avgHR: Double?,
        rallyCount: Int,
        outputSpark: [Double],
        rallies: [RallyMomentRecord] = [],
        personaRaw: String,
        finishedAfterCritical: Bool,
        elevationGainM: Double = 0,
        elevationLossM: Double = 0,
        movingDurationSec: Double = 0,
        gapAveragePaceSecPerKm: Double? = nil,
        splits: [LapSplitRecord] = [],
        hrZones: [HRZoneBucket] = [],
        routeCoordinates: [GPSBreadcrumb] = [],
        personalBests: [PersonalBestAchievement] = [],
        activeEnergyKcal: Double = 0,
        reportHeadline: String? = nil,
        reportDebrief: String? = nil,
        reportQuote: String? = nil,
        reportGrade: String? = nil
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.activityRaw = activityRaw
        self.durationSec = durationSec
        self.distanceM = distanceM
        self.avgHR = avgHR
        self.rallyCount = rallyCount
        self.outputSpark = outputSpark
        self.rallies = rallies
        self.personaRaw = personaRaw
        self.finishedAfterCritical = finishedAfterCritical
        self.elevationGainM = elevationGainM
        self.elevationLossM = elevationLossM
        self.movingDurationSec = movingDurationSec
        self.gapAveragePaceSecPerKm = gapAveragePaceSecPerKm
        self.activeEnergyKcal = activeEnergyKcal
        self.reportHeadline = reportHeadline
        self.reportDebrief = reportDebrief
        self.reportQuote = reportQuote
        self.reportGrade = reportGrade

        self.splitsData = try? JSONEncoder().encode(splits)
        self.hrZonesData = try? JSONEncoder().encode(hrZones)
        self.routeCoordinatesData = try? JSONEncoder().encode(routeCoordinates)
        self.personalBestsData = try? JSONEncoder().encode(personalBests)
    }

    var activity: ActivityKind { ActivityKind(rawValue: activityRaw) ?? .running }

    var splits: [LapSplitRecord] {
        guard let data = splitsData else { return [] }
        return (try? JSONDecoder().decode([LapSplitRecord].self, from: data)) ?? []
    }

    var hrZones: [HRZoneBucket] {
        guard let data = hrZonesData else { return [] }
        return (try? JSONDecoder().decode([HRZoneBucket].self, from: data)) ?? []
    }

    var routeCoordinates: [GPSBreadcrumb] {
        guard let data = routeCoordinatesData else { return [] }
        return (try? JSONDecoder().decode([GPSBreadcrumb].self, from: data)) ?? []
    }

    var personalBests: [PersonalBestAchievement] {
        guard let data = personalBestsData else { return [] }
        return (try? JSONDecoder().decode([PersonalBestAchievement].self, from: data)) ?? []
    }

    var sharePersona: Persona {
        Persona.all.first(where: { $0.id.rawValue == personaRaw }) ?? Persona.named(.sarge)
    }

    var shareReport: CoachFieldReport {
        if let headline = reportHeadline,
           let debrief = reportDebrief,
           let quote = reportQuote,
           let grade = reportGrade {
            return CoachFieldReport(
                headline: headline,
                debrief: debrief,
                turningPointText: debrief,
                athleteGrade: CoachGrade.normalized(grade),
                coachQuote: quote
            )
        }
        return CoachFieldReport(
            headline: "THE WORK GOT DONE.",
            debrief: "You covered \(Formatters.km(distanceM)) in \(Formatters.clock(durationSec)). The record is in the book. Carry it into the next round.",
            turningPointText: "You kept moving and finished the session.",
            athleteGrade: "A",
            coachQuote: "The street keeps receipts. So do we."
        )
    }
}

@Model
final class RallyMomentRecord {
    var id: UUID
    var t: Double
    var kindRaw: String
    var text: String
    var aftermath: String

    init(t: Double, kindRaw: String, text: String, aftermath: String) {
        self.id = UUID()
        self.t = t
        self.kindRaw = kindRaw
        self.text = text
        self.aftermath = aftermath
    }
}
