import Foundation

/// Date math for the Home run calendar. Weeks start on Monday.
enum HomeRunCalendarModel {
    static let collapsedWeekCount = 2

    static func calendar(timeZone: TimeZone = .current) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.timeZone = timeZone
        calendar.firstWeekday = 2
        return calendar
    }

    static func startOfDay(_ date: Date, calendar: Calendar = calendar()) -> Date {
        calendar.startOfDay(for: date)
    }

    static func runDays(from starts: [Date], calendar: Calendar = calendar()) -> Set<Date> {
        Set(starts.map { startOfDay($0, calendar: calendar) })
    }

    static func firstRunDay(from starts: [Date], calendar: Calendar = calendar()) -> Date? {
        starts.map { startOfDay($0, calendar: calendar) }.min()
    }

    /// Monday of the week that contains `date`.
    static func startOfWeek(containing date: Date, calendar: Calendar = calendar()) -> Date {
        let day = startOfDay(date, calendar: calendar)
        let weekday = calendar.component(.weekday, from: day)
        let daysFromMonday = (weekday + 5) % 7
        return calendar.date(byAdding: .day, value: -daysFromMonday, to: day) ?? day
    }

    /// Two Monday-Sunday weeks ending with the week that contains `now`.
    static func collapsedDays(now: Date = Date(), calendar: Calendar = calendar()) -> [Date] {
        let thisWeek = startOfWeek(containing: now, calendar: calendar)
        let firstWeek = calendar.date(byAdding: .day, value: -7 * (collapsedWeekCount - 1), to: thisWeek) ?? thisWeek
        return (0..<(collapsedWeekCount * 7)).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: firstWeek)
        }
    }

    static func collapsedWeeks(now: Date = Date(), calendar: Calendar = calendar()) -> [[Date]] {
        let days = collapsedDays(now: now, calendar: calendar)
        return stride(from: 0, to: days.count, by: 7).map { start in
            Array(days[start..<min(start + 7, days.count)])
        }
    }

    /// Monday-Sunday weeks before the resting two-week window, oldest first.
    static func historyWeeks(
        firstRun: Date?,
        now: Date = Date(),
        calendar: Calendar = calendar()
    ) -> [[Date]] {
        guard let firstRun else { return [] }
        let restStart = startOfWeek(
            containing: collapsedDays(now: now, calendar: calendar)[0],
            calendar: calendar
        )
        var cursor = startOfWeek(containing: firstRun, calendar: calendar)
        var weeks: [[Date]] = []
        while cursor < restStart {
            let week = (0..<7).compactMap { offset in
                calendar.date(byAdding: .day, value: offset, to: cursor)
            }
            weeks.append(week)
            guard let next = calendar.date(byAdding: .day, value: 7, to: cursor) else { break }
            cursor = next
        }
        return weeks
    }

    /// Month title for a week that opens history or contains the first of a month.
    static func monthLabel(
        for week: [Date],
        isFirstHistoryWeek: Bool,
        calendar: Calendar = calendar()
    ) -> String? {
        if let firstOfMonth = week.first(where: { dayNumber($0, calendar: calendar) == 1 }) {
            return monthTitle(firstOfMonth, calendar: calendar)
        }
        if isFirstHistoryWeek, let monday = week.first {
            return monthTitle(monday, calendar: calendar)
        }
        return nil
    }

    /// Month starts from the first run through the month that contains `now`, oldest first.
    static func monthStarts(
        firstRun: Date?,
        now: Date = Date(),
        calendar: Calendar = calendar()
    ) -> [Date] {
        let current = startOfMonth(now, calendar: calendar)
        let earliest = startOfMonth(firstRun ?? now, calendar: calendar)
        var months: [Date] = []
        var cursor = earliest
        while cursor <= current {
            months.append(cursor)
            guard let next = calendar.date(byAdding: .month, value: 1, to: cursor) else { break }
            cursor = next
        }
        return months
    }

    static func startOfMonth(_ date: Date, calendar: Calendar = calendar()) -> Date {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: parts) ?? startOfDay(date, calendar: calendar)
    }

    /// Leading `nil` pads so the first real day sits on its Monday-based weekday.
    static func monthGrid(for monthStart: Date, calendar: Calendar = calendar()) -> [Date?] {
        let start = startOfMonth(monthStart, calendar: calendar)
        let weekday = calendar.component(.weekday, from: start)
        let leading = (weekday + 5) % 7
        let dayCount = calendar.range(of: .day, in: .month, for: start)?.count ?? 0
        var cells: [Date?] = Array(repeating: nil, count: leading)
        for offset in 0..<dayCount {
            cells.append(calendar.date(byAdding: .day, value: offset, to: start))
        }
        while cells.count % 7 != 0 {
            cells.append(nil)
        }
        return cells
    }

    static func dayNumber(_ date: Date, calendar: Calendar = calendar()) -> Int {
        calendar.component(.day, from: date)
    }

    static func weekdayLetter(_ date: Date, calendar: Calendar = calendar()) -> String {
        let symbols = ["S", "M", "T", "W", "T", "F", "S"]
        let weekday = calendar.component(.weekday, from: date)
        return symbols[weekday - 1]
    }

    static let weekdayHeaders = ["M", "T", "W", "T", "F", "S", "S"]

    static func monthTitle(_ monthStart: Date, calendar: Calendar = calendar()) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "LLLL yyyy"
        return formatter.string(from: monthStart)
    }

    static func accessibilityDate(_ date: Date, calendar: Calendar = calendar()) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "d MMMM"
        return formatter.string(from: date)
    }
}
