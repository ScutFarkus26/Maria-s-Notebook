import SwiftUI

// MARK: - Reusable Calendar Grid

/// A generic perpetual calendar grid: months as horizontal columns, days 1-31 as rows.
/// The caller supplies a `dayContent` closure to render each day cell.
struct CalendarGridView<DayContent: View, HeaderTrailing: View>: View {
    let title: String
    let columnWidth: CGFloat
    let yearRange: ClosedRange<Int>
    let nonSchoolCells: Set<CellID>
    /// One whole year at a time, all twelve months and every day sized to the
    /// space there is, with no scrolling sideways (the Mac's Settings window).
    /// Off, the grid is the endless strip of fixed-width month columns.
    let fitsYear: Bool
    @ViewBuilder let headerTrailing: () -> HeaderTrailing
    @ViewBuilder let dayContent: (CellID, Bool, Bool) -> DayContent

    /// The year the header shows. Only the arrows and Today scroll the grid;
    /// scrolling by hand just updates the label (2026-10-11 hunt, #40: a label
    /// change scrolled too, so crossing New Year jumped half a year, and the
    /// first arrow press was swallowed by a leftover suppress flag).
    @State private var displayYear: Int
    @State private var scrollProxy: ScrollViewProxy?
    @State private var programmaticScrollInFlight = false
    @State private var scrollSettleTask: Task<Void, Never>?
    /// The whole-year grid's height, which alone sizes its rows. Kept here
    /// rather than read in a `GeometryReader`, whose closure rebuilt all 372
    /// days on every width change too: each frame of a Settings sidebar drag.
    @State private var fitHeight: CGFloat = 0
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @Environment(\.navigationPush) private var enclosingPush

    init(
        title: String,
        columnWidth: CGFloat = 164,
        yearRange: ClosedRange<Int>,
        nonSchoolCells: Set<CellID>,
        fitsYear: Bool = false,
        @ViewBuilder headerTrailing: @escaping () -> HeaderTrailing,
        @ViewBuilder dayContent: @escaping (CellID, Bool, Bool) -> DayContent
    ) {
        self.title = title
        self.columnWidth = columnWidth
        self.yearRange = yearRange
        self.nonSchoolCells = nonSchoolCells
        self.fitsYear = fitsYear
        self.headerTrailing = headerTrailing
        self.dayContent = dayContent
        displayYear = AppCalendar.shared.component(.year, from: Date())
    }

    private var allMonths: [MonthID] {
        yearRange.flatMap { year in
            (1...12).map { MonthID(year: year, month: $0) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            if showsWholeYear {
                yearFitGrid
            } else {
                scrollingGrid
            }
        }
    }

    /// Whole-year mode, except on a phone, whose two columns couldn't hold twelve.
    private var showsWholeYear: Bool { fitsYear && !isCompact }

    private var scrollingGrid: some View {
        ScrollViewReader { proxy in
            ScrollView([.horizontal, .vertical]) {
                calendarGrid
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
            .onAppear {
                scrollProxy = proxy
                scrollToCurrentMonth(proxy)
            }
        }
    }

    // MARK: - Whole year

    /// Twelve columns sharing the width and 31 rows sharing the height, so the
    /// year fits the window. A window too short for rows of `minRowHeight`
    /// scrolls up and down; it never scrolls sideways.
    private var yearFitGrid: some View {
        let headerHeight: CGFloat = 22
        let available = fitHeight - headerHeight - Self.fitVerticalPadding
        let rowHeight = max(Self.minRowHeight, floor(available / 31))
        return ScrollView(.vertical) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(1...12, id: \.self) { month in
                    fitMonthColumn(
                        MonthID(year: displayYear, month: month),
                        headerHeight: headerHeight, rowHeight: rowHeight
                    )
                    .frame(maxWidth: .infinity)
                    if month < 12 {
                        Divider().opacity(0.5)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, Self.fitVerticalPadding)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fitHeight = $0 }
    }

    private static var minRowHeight: CGFloat { 16 }
    private static var fitVerticalPadding: CGFloat { 8 }

    private func fitMonthColumn(_ monthID: MonthID, headerHeight: CGFloat, rowHeight: CGFloat) -> some View {
        let days = daysInMonth(monthID)
        let abbrev = Calendar.current.shortMonthSymbols[monthID.month - 1].uppercased()
        let isThisMonth = isCurrentMonth(monthID)

        return VStack(spacing: 0) {
            Text(abbrev)
                .font(.caption.weight(.semibold))
                .foregroundStyle(isThisMonth ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(HierarchicalShapeStyle.tertiary))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 6)
                .frame(height: headerHeight)

            ForEach(1...31, id: \.self) { day in
                if day <= days {
                    let cellID = CellID(year: monthID.year, month: monthID.month, day: day)
                    dayContent(cellID, isTodayCell(cellID), nonSchoolCells.contains(cellID))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: rowHeight)
                } else {
                    Color.clear.frame(height: rowHeight)
                }
            }
        }
    }

    private func isCurrentMonth(_ monthID: MonthID) -> Bool {
        let cal = AppCalendar.shared
        let now = Date()
        return cal.component(.year, from: now) == monthID.year
            && cal.component(.month, from: now) == monthID.month
    }

    // MARK: - Header

    @ViewBuilder
    private var header: some View {
        if isCompact {
            // On a phone the page sits in a navigation stack whose bar holds
            // the way back, so the title goes to that bar and the bar stays.
            HStack {
                Spacer()
                headerControls
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .navigationTitle(title)
        } else {
            HStack {
                Text(title)
                    .font(.system(.largeTitle, design: .rounded).weight(.heavy))

                Spacer()

                headerControls
            }
            .padding()
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
        }
    }

    @ViewBuilder
    private var headerControls: some View {
        headerTrailing()

        HStack(spacing: 8) {
            Button {
                showYear(displayYear - 1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .disabled(displayYear <= yearRange.lowerBound)
            .accessibilityLabel("Previous Year")

            Text(String(displayYear))
                .font(.body.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)

            Button {
                showYear(displayYear + 1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .disabled(displayYear >= yearRange.upperBound)
            .accessibilityLabel("Next Year")

            Button("Today") {
                scrollToToday()
            }
            .font(.subheadline.weight(.medium))
            .buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
            .padding(.leading, 4)
        }
    }

    // MARK: - Grid

    private var calendarGrid: some View {
        LazyHStack(alignment: .top, spacing: 0) {
            ForEach(allMonths) { monthID in
                monthColumn(monthID)
                    .id(monthID)
                    .onAppear { trackVisibleYear(monthID) }
            }
        }
    }

    private func trackVisibleYear(_ monthID: MonthID) {
        guard !programmaticScrollInFlight else { return }
        if monthID.month <= 6 && monthID.year != displayYear {
            displayYear = monthID.year
        }
    }

    private func monthColumn(_ monthID: MonthID) -> some View {
        let days = daysInMonth(monthID)
        // Locale month names: `AppCalendar.shared` carries no locale and would render "M01".
        let abbrev = Calendar.current.shortMonthSymbols[monthID.month - 1].uppercased()

        return VStack(spacing: 0) {
            Text("\(abbrev) \(String(monthID.year))")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.top, 4)
                .padding(.bottom, 6)

            ForEach(1...days, id: \.self) { day in
                let cellID = CellID(year: monthID.year, month: monthID.month, day: day)
                dayContent(cellID, isTodayCell(cellID), nonSchoolCells.contains(cellID))
            }
        }
        .frame(width: columnWidth)
    }

    // MARK: - Helpers

    private func daysInMonth(_ monthID: MonthID) -> Int {
        let cal = AppCalendar.shared
        var comps = DateComponents()
        comps.year = monthID.year
        comps.month = monthID.month
        comps.day = 1
        guard let date = cal.date(from: comps),
              let range = cal.range(of: .day, in: .month, for: date) else { return 30 }
        return range.count
    }

    func isTodayCell(_ cellID: CellID) -> Bool {
        let now = Date()
        let cal = AppCalendar.shared
        return cal.component(.year, from: now) == cellID.year
            && cal.component(.month, from: now) == cellID.month
            && cal.component(.day, from: now) == cellID.day
    }

    // MARK: - Scroll

    private func scrollToCurrentMonth(_ proxy: ScrollViewProxy) {
        beginProgrammaticScroll()
        displayYear = AppCalendar.shared.component(.year, from: Date())
        proxy.scrollTo(todayOffsetTarget(), anchor: .topLeading)
    }

    private func scrollToToday() {
        if showsWholeYear {
            displayYear = AppCalendar.shared.component(.year, from: Date())
            return
        }
        guard let proxy = scrollProxy else { return }
        beginProgrammaticScroll()
        displayYear = AppCalendar.shared.component(.year, from: Date())
        withAnimation(.easeInOut(duration: 0.3)) {
            proxy.scrollTo(todayOffsetTarget(), anchor: .topLeading)
        }
    }

    /// The year arrows: show January of `year`.
    private func showYear(_ year: Int) {
        guard yearRange.contains(year) else { return }
        if showsWholeYear {
            displayYear = year
            return
        }
        guard let proxy = scrollProxy else { return }
        beginProgrammaticScroll()
        displayYear = year
        withAnimation(.easeInOut(duration: 0.3)) {
            proxy.scrollTo(MonthID(year: year, month: 1), anchor: .topLeading)
        }
    }

    /// Columns appearing during a programmatic scroll don't move the label;
    /// the latest scroll's settle time wins over an earlier one's.
    private func beginProgrammaticScroll() {
        programmaticScrollInFlight = true
        scrollSettleTask?.cancel()
        scrollSettleTask = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            programmaticScrollInFlight = false
        }
    }

    /// The column scrolled to the leading edge: two months back, so a wide
    /// window shows the recent past beside today. A phone shows only two
    /// columns, and two months back left today off screen, so it starts on
    /// this month. (The anchors are `.topLeading`: `.leading` also centered
    /// the grid vertically, which scrolled the month names off the top.)
    private func todayOffsetTarget() -> MonthID {
        let cal = AppCalendar.shared
        let now = Date()
        let y = cal.component(.year, from: now)
        let m = cal.component(.month, from: now)
        let monthsBack = isCompact ? 0 : 2
        if m > monthsBack {
            return MonthID(year: y, month: m - monthsBack)
        } else {
            return MonthID(year: y - 1, month: m + 12 - monthsBack)
        }
    }

    /// Also true in the iPad mini's More tab, whose bar holds the back button.
    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact || enclosingPush != nil
        #else
        false
        #endif
    }
}
