import SwiftUI

struct HomeRunCalendarView: View {
    let sessions: [WorkoutSessionRecord]
    var onOpenSession: (WorkoutSessionRecord) -> Void

    private let calendar = HomeRunCalendarModel.calendar()

    private var liveStarts: [Date] {
        sessions.filter { $0.deletedAt == nil }.map(\.startedAt)
    }

    private var runDays: Set<Date> {
        HomeRunCalendarModel.runDays(from: liveStarts, calendar: calendar)
    }

    private var firstRun: Date? {
        HomeRunCalendarModel.firstRunDay(from: liveStarts, calendar: calendar)
    }

    private var historyWeeks: [[Date]] {
        HomeRunCalendarModel.historyWeeks(firstRun: firstRun, calendar: calendar)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !historyWeeks.isEmpty {
                historySection
            }

            restSection
                .id("calendar.rest")
        }
        .accessibilityLabel("Run calendar")
        .accessibilityIdentifier("home.runCalendar")
    }

    static var weekdayHeader: some View {
        HStack(spacing: 0) {
            ForEach(Array(HomeRunCalendarModel.weekdayHeaders.enumerated()), id: \.offset) { _, letter in
                Text(letter)
                    .font(Theme.label(11, .bold))
                    .tracking(0.8)
                    .foregroundStyle(Theme.textMuted)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let firstRun {
                Text("First run · \(HomeRunCalendarModel.accessibilityDate(firstRun, calendar: calendar))")
                    .font(Theme.body(12))
                    .foregroundStyle(Theme.textMuted)
            }
            ForEach(Array(historyWeeks.enumerated()), id: \.offset) { index, week in
                VStack(alignment: .leading, spacing: 8) {
                    if let label = HomeRunCalendarModel.monthLabel(
                        for: week,
                        isFirstHistoryWeek: index == 0,
                        calendar: calendar
                    ) {
                        Text(label.uppercased())
                            .font(Theme.label(11, .bold))
                            .tracking(1.2)
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.top, index == 0 ? 2 : 8)
                    }
                    weekRow(week, compact: false)
                }
            }
        }
        .padding(.bottom, 6)
    }

    private var restSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(HomeRunCalendarModel.collapsedWeeks(calendar: calendar).enumerated()), id: \.offset) { _, week in
                weekRow(week, compact: true)
            }
        }
    }

    private func weekRow(_ week: [Date], compact: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(week, id: \.self) { day in
                dayCell(day, compact: compact)
            }
        }
    }

    private func dayCell(_ day: Date, compact: Bool) -> some View {
        let start = HomeRunCalendarModel.startOfDay(day, calendar: calendar)
        let today = HomeRunCalendarModel.startOfDay(Date(), calendar: calendar)
        let isRun = runDays.contains(start)
        let isToday = start == today
        let isFuture = start > today
        let beforeFirst = firstRun.map { start < $0 } ?? false
        let session = latestSession(on: start)

        return Button {
            if let session {
                onOpenSession(session)
            }
        } label: {
            Text("\(HomeRunCalendarModel.dayNumber(day, calendar: calendar))")
                .font(Theme.label(compact ? 13 : 12, .bold))
                .monospacedDigit()
                .foregroundStyle(dayForeground(isRun: isRun, isToday: isToday, isFuture: isFuture || beforeFirst))
                .frame(maxWidth: .infinity, minHeight: compact ? 28 : 32)
                .background {
                    if isRun {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Theme.ember)
                    }
                }
                .overlay {
                    if isToday {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(isRun ? Theme.onAccent.opacity(0.85) : Theme.textPrimary, lineWidth: 1)
                    }
                }
        }
        .buttonStyle(.plain)
        .disabled(session == nil)
        .opacity((isFuture || beforeFirst) && !isRun ? 0.38 : 1)
        .accessibilityLabel(dayAccessibility(day, isRun: isRun, isToday: isToday))
        .accessibilityHint(session == nil ? "" : "Opens this run")
    }

    private func dayForeground(isRun: Bool, isToday: Bool, isFuture: Bool) -> Color {
        if isRun { return Theme.onAccent }
        if isToday { return Theme.textPrimary }
        if isFuture { return Theme.textMuted }
        return Theme.textSecondary
    }

    private func latestSession(on day: Date) -> WorkoutSessionRecord? {
        sessions
            .filter { $0.deletedAt == nil && HomeRunCalendarModel.startOfDay($0.startedAt, calendar: calendar) == day }
            .max(by: { $0.startedAt < $1.startedAt })
    }

    private func dayAccessibility(_ day: Date, isRun: Bool, isToday: Bool) -> String {
        var parts = [HomeRunCalendarModel.accessibilityDate(day, calendar: calendar)]
        if isToday { parts.append("today") }
        parts.append(isRun ? "run" : "no run")
        return parts.joined(separator: ", ")
    }
}

/// Keeps the Home calendar rest position stable without fighting the scroll view during a drag.
struct HomeCalendarScrollController: UIViewRepresentable {
    var restOffset: CGFloat
    var enabled: Bool
    var onChange: (CGFloat) -> Void

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.restOffset = restOffset
        view.enabled = enabled
        view.onChange = onChange
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.restOffset = restOffset
        uiView.enabled = enabled
        uiView.onChange = onChange
        uiView.attachIfPossible()
    }

    final class ProbeView: UIView {
        var restOffset: CGFloat = 0
        var enabled = false
        var onChange: ((CGFloat) -> Void)?

        private weak var scrollView: UIScrollView?
        private let proxy = ScrollDelegateProxy()
        private var lastOffset: CGFloat?
        private var gestureStartOffset: CGFloat = 0
        private var startedAtRest = false
        private var startedInHistory = false
        private var startedBelow = false

        private let resistanceDistance: CGFloat = 72
        private let restSlop: CGFloat = 14

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil {
                detach()
                return
            }
            attachIfPossible()
            DispatchQueue.main.async { [weak self] in
                self?.attachIfPossible()
            }
        }

        func attachIfPossible() {
            guard window != nil, let scroll = enclosingScrollView() else { return }
            if scrollView !== scroll || scroll.delegate !== proxy {
                proxy.owner = self
                if scroll.delegate !== proxy {
                    proxy.original = scroll.delegate
                    scroll.delegate = proxy
                }
                scrollView = scroll
            }
            report(scroll.contentOffset.y)
        }

        fileprivate func scrollWillBeginDragging(_ scroll: UIScrollView) {
            gestureStartOffset = scroll.contentOffset.y
            startedAtRest = abs(gestureStartOffset - restOffset) <= restSlop
            startedInHistory = gestureStartOffset < restOffset - restSlop
            startedBelow = gestureStartOffset > restOffset + restSlop
        }

        fileprivate func scrollDidScroll(_ scroll: UIScrollView) {
            report(scroll.contentOffset.y)
        }

        fileprivate func adjustEndTarget(
            _ scroll: UIScrollView,
            targetContentOffset: UnsafeMutablePointer<CGPoint>
        ) {
            guard enabled, restOffset > 1 else { return }
            let rest = restOffset
            let target = targetContentOffset.pointee.y
            let historyReveal = rest - target

            if startedAtRest, historyReveal > 0, historyReveal < resistanceDistance {
                targetContentOffset.pointee.y = rest
                return
            }
            if startedInHistory, target > rest {
                targetContentOffset.pointee.y = rest
                return
            }
            if startedBelow, target < rest {
                targetContentOffset.pointee.y = rest
            }
        }

        private func report(_ offset: CGFloat) {
            if lastOffset != offset {
                lastOffset = offset
                onChange?(offset)
            }
        }

        private func detach() {
            if let scroll = scrollView, scroll.delegate === proxy {
                scroll.delegate = proxy.original
            }
            proxy.original = nil
            proxy.owner = nil
            scrollView = nil
        }

        private func enclosingScrollView() -> UIScrollView? {
            var current: UIView? = self
            while let node = current {
                if let scroll = node as? UIScrollView {
                    return scroll
                }
                current = node.superview
            }
            return nil
        }
    }
}

/// Forwards SwiftUI's scroll callbacks and only changes the landing offset.
private final class ScrollDelegateProxy: NSObject, UIScrollViewDelegate {
    weak var original: UIScrollViewDelegate?
    weak var owner: HomeCalendarScrollController.ProbeView?

    override func responds(to aSelector: Selector!) -> Bool {
        if super.responds(to: aSelector) { return true }
        return original?.responds(to: aSelector) ?? false
    }

    override func forwardingTarget(for aSelector: Selector!) -> Any? {
        if original?.responds(to: aSelector) == true {
            return original
        }
        return super.forwardingTarget(for: aSelector)
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        owner?.scrollWillBeginDragging(scrollView)
        original?.scrollViewWillBeginDragging?(scrollView)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        owner?.scrollDidScroll(scrollView)
        original?.scrollViewDidScroll?(scrollView)
    }

    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView,
        withVelocity velocity: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        original?.scrollViewWillEndDragging?(
            scrollView,
            withVelocity: velocity,
            targetContentOffset: targetContentOffset
        )
        owner?.adjustEndTarget(scrollView, targetContentOffset: targetContentOffset)
    }
}
