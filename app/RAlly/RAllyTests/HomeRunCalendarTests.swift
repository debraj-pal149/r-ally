import XCTest
@testable import RAlly

final class HomeRunCalendarTests: XCTestCase {
    private var calendar: Calendar {
        HomeRunCalendarModel.calendar(timeZone: TimeZone(secondsFromGMT: 0)!)
    }

    func testCollapsedWeeksAreTwoMondaySundayRowsEndingThisWeek() throws {
        let now = try date("2026-12-20")
        let weeks = HomeRunCalendarModel.collapsedWeeks(now: now, calendar: calendar)

        XCTAssertEqual(weeks.count, 2)
        XCTAssertEqual(weeks[0].map { HomeRunCalendarModel.dayNumber($0, calendar: calendar) }, [7, 8, 9, 10, 11, 12, 13])
        XCTAssertEqual(weeks[1].map { HomeRunCalendarModel.dayNumber($0, calendar: calendar) }, [14, 15, 16, 17, 18, 19, 20])
        XCTAssertEqual(HomeRunCalendarModel.weekdayLetter(weeks[0][0], calendar: calendar), "M")
        XCTAssertEqual(HomeRunCalendarModel.weekdayLetter(weeks[1][6], calendar: calendar), "S")
    }

    func testCollapsedWeeksKeepFutureDaysInTheCurrentWeek() throws {
        let now = try date("2026-12-16")
        let days = HomeRunCalendarModel.collapsedDays(now: now, calendar: calendar)

        XCTAssertEqual(days.count, 14)
        XCTAssertEqual(HomeRunCalendarModel.dayNumber(days.first!, calendar: calendar), 7)
        XCTAssertEqual(HomeRunCalendarModel.dayNumber(days.last!, calendar: calendar), 20)
    }

    func testRunDaysCollapseMultipleSessionsOnTheSameDate() throws {
        let starts = try [date("2026-12-14", hour: 6), date("2026-12-14", hour: 18), date("2026-12-16", hour: 7)]
        let days = HomeRunCalendarModel.runDays(from: starts, calendar: calendar)

        XCTAssertEqual(days.count, 2)
        XCTAssertTrue(days.contains(try date("2026-12-14")))
        XCTAssertEqual(HomeRunCalendarModel.firstRunDay(from: starts, calendar: calendar), try date("2026-12-14"))
    }

    func testMonthStartsRunFromFirstRunThroughCurrentMonth() throws {
        let months = HomeRunCalendarModel.monthStarts(
            firstRun: try date("2026-10-10"),
            now: try date("2026-12-20"),
            calendar: calendar
        )

        XCTAssertEqual(months.map { HomeRunCalendarModel.monthTitle($0, calendar: calendar) }, [
            "October 2026",
            "November 2026",
            "December 2026",
        ])
    }

    func testHistoryWeeksRunFromFirstRunUpToTheRestingTwoWeeks() throws {
        let weeks = HomeRunCalendarModel.historyWeeks(
            firstRun: try date("2026-10-10"),
            now: try date("2026-12-20"),
            calendar: calendar
        )

        XCTAssertEqual(HomeRunCalendarModel.dayNumber(weeks.first![0], calendar: calendar), 5)
        XCTAssertEqual(HomeRunCalendarModel.monthTitle(weeks.first![0], calendar: calendar), "October 2026")
        XCTAssertEqual(HomeRunCalendarModel.dayNumber(weeks.last![0], calendar: calendar), 30)
        XCTAssertEqual(HomeRunCalendarModel.dayNumber(weeks.last![6], calendar: calendar), 6)
        XCTAssertEqual(
            HomeRunCalendarModel.monthLabel(for: weeks[0], isFirstHistoryWeek: true, calendar: calendar),
            "October 2026"
        )
    }

    func testDecemberGridStartsOnTuesdayAndKeepsDateNumbers() throws {
        let cells = HomeRunCalendarModel.monthGrid(for: try date("2026-12-01"), calendar: calendar)
        let numbers = cells.map { $0.map { HomeRunCalendarModel.dayNumber($0, calendar: calendar) } }

        XCTAssertNil(numbers[0])
        XCTAssertEqual(numbers[1], 1)
        XCTAssertEqual(numbers[20], 20)
        XCTAssertEqual(cells.compactMap { $0 }.count, 31)
    }

    private func date(_ stamp: String, hour: Int = 0) throws -> Date {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = hour == 0 ? "yyyy-MM-dd" : "yyyy-MM-dd HH"
        let value = hour == 0 ? stamp : "\(stamp) \(String(format: "%02d", hour))"
        return try XCTUnwrap(formatter.date(from: value))
    }
}
