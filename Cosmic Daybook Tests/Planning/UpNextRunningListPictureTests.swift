import SwiftUI
import Testing
@testable import CosmicDaybook

/// The Up next page drawn from its real views with `ImageRenderer`, on a
/// made-up class (the simulator's Sample Class has no lessons to list). With
/// `UP_NEXT_PICTURES` set (pass `TEST_RUNNER_UP_NEXT_PICTURES=<folder>`) the
/// pictures are saved there. iPad mini widths: 744 points upright, 1133 sideways.
@Suite("Up next running list pictures")
@MainActor
struct UpNextRunningListPictureTests {

    private let calendar = AppCalendar.shared

    private func fixture() throws -> UpNextRunningList {
        let monday = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)))
        let now = try #require(calendar.date(byAdding: .minute, value: 9 * 60 + 40, to: monday))
        let names = [
            "A": "Maya S", "B": "Theo R", "C": "Dalia K", "D": "Noa B", "E": "Leah M", "F": "Ari P",
            "G": "Zahava W", "H": "Leiba A"
        ]
        let lunch = [
            UpNextBusy(start: 690, end: 750, title: "Lunch"), UpNextBusy(start: 750, end: 780, title: "Recess"),
            UpNextBusy(start: 780, end: 810, title: "Quiet time")
        ]
        // As Danny's Tuesday runs: short groups, six in Book Club, two at once.
        let kodesh = UpNextBusy(start: 600, end: 625, title: "Kodesh group", children: ["C", "D", "G"])
        let bookClub = UpNextBusy(
            start: 615, end: 645, title: "Book Club: A Little Princess", children: ["A", "B", "E", "F", "G", "H"]
        )
        let kodeshLater = UpNextBusy(start: 650, end: 680, title: "Kodesh group", children: ["E", "H"])
        let days = (0..<4).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: monday).map {
                UpNextTimingDay(day: $0, start: 525, cleanUp: 915, classBlocks: lunch, childrenBusy: [kodesh, bookClub, kodeshLater])
            }
        }
        let ledger = UpNextLedger.inMemory()
        let started = UUID().uuidString
        ledger.setStarted(monday.addingTimeInterval(562 * 60), planID: started)
        let given = UUID().uuidString
        let lessons: [(String, [String])] = [
            ("Bead Frame: Addition", ["A", "B"]),
            ("Checkerboard", ["E"]),
            ("Parts of Speech: Verbs", ["C", "D"]),
            ("Area of a Triangle", ["F", "A"]),
            ("Timeline of Life", ["B", "E", "F"]),
            ("Fractions: Equivalence", ["C"]),
            ("Sentence Analysis", ["D", "E"]),
            ("Long Division", ["A", "F"]),
            ("Map of Africa", ["B", "C"]),
            ("Water Cycle", ["D", "F"]),
            ("Prefixes", ["A", "E"]),
            ("Squaring", ["B", "D"]),
            ("Fundamental Needs", ["C", "E", "F"])
        ]
        let givenAt = calendar.date(byAdding: .minute, value: 555, to: monday)
        let picks = lessons.enumerated().map { index, lesson in
            UpNextRunningListBuilder.Pick(
                lessonID: lesson.0, lessonName: lesson.0, children: lesson.1,
                childNames: lesson.1.compactMap { names[$0] }.joined(separator: ", "),
                planID: [given, started, nil][min(index, 2)], givenAt: index == 0 ? givenAt : nil,
                subject: UpNextSubject.allCases[index % UpNextSubject.allCases.count]
            )
        }
        ledger.setPinned(true, UpNextToken(planID: nil, lessonID: "Timeline of Life", children: ["B", "E", "F"]))
        var list = UpNextRunningListBuilder.build(
            picks: picks, ledger: ledger, days: days, now: now, calendar: calendar
        )
        list.names = names
        return list
    }

    private func save(_ data: Data, _ name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["UP_NEXT_PICTURES"].map({ URL(fileURLWithPath: $0) })
        else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: folder.appendingPathComponent("\(name).png"))
    }

    @Test("The list, the calendar and the day sheet draw")
    func draws() throws {
        let list = try fixture()
        let today = try #require(list.days.first?.day)
        let dayName: (Int) -> String = { index in
            list.days.indices.contains(index)
                ? UpNextRunningWords.dayName(list.days[index].day, today: today, calendar: calendar) : "Later"
        }
        let rows = VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(list.rows.enumerated()), id: \.element.id) { index, row in
                if index == list.firstDayEndsBefore {
                    Text("──── Today probably ends here ────").font(.caption).foregroundStyle(.orange)
                }
                UpNextRunningRowView(row: row, dayName: dayName, names: list.names, onPin: {}, onLength: { _ in })
                Divider()
            }
        }
        .padding(20)
        for scheme in [ColorScheme.light, .dark] {
            let data = try #require(LessonTimePictures.png(rows, scheme: scheme, width: 744))
            try save(data, "List - iPad mini - \(scheme == .light ? "light" : "dark")")
        }
        try drawCalendar(list, today: today)
        let sheet = UpNextDaySheetPage(list: list, today: today)
        try save(try #require(LessonTimePictures.png(sheet, scheme: .light, background: .white)), "Day sheet")
        #expect(list.rows.count == 13)
    }

    /// The Calendar as day columns: three across (a Mac or an iPad
    /// sideways), and the strip with two below (an iPad mini upright), Away
    /// on and off, light and dark, today done for the day.
    private func drawCalendar(_ list: UpNextRunningList, today: Date) throws {
        var list = list
        let monday = calendar.startOfDay(for: today)
        let tuesday = try #require(calendar.date(byAdding: .day, value: 1, to: monday))
        list.meetings = [tuesday: ["A", "C"]]
        // As the builder leaves a done today: given and started lessons stay;
        // the rest have moved on (two shown as moved, from tomorrow's list).
        list.rows.removeAll { $0.timed.dayIndex == 0 && !$0.isGiven && !$0.isStarted }
        let moved = list.rows.filter { !$0.isGiven && $0.timed.dayIndex == 1 }.prefix(2).map(\.token)
        list.doneDays = [monday: Array(moved)]
        for scheme in [ColorScheme.light, .dark] {
            let wide = UpNextRunningCalendarDays(list: list, today: today, columnWidth: (1133 - 44) / 3)
                .padding(12)
                .frame(width: 1133, alignment: .leading)
            let name = scheme == .light ? "light" : "dark"
            let png = try #require(LessonTimePictures.png(wide, scheme: scheme, background: Garden.paper))
            try save(png, "Calendar - three across - \(name)")
        }
        let noAway = UpNextRunningCalendarDays(list: list, today: today, columnWidth: (1133 - 44) / 3, showsAway: false)
            .padding(12)
            .frame(width: 1133, alignment: .leading)
        let noAwayPNG = try #require(LessonTimePictures.png(noAway, scheme: .light, background: Garden.paper))
        try save(noAwayPNG, "Calendar - three across - no Away")
        let days = list.days.indices.map { UpNextCalendarDay(list: list, index: $0, today: today, calendar: calendar) }
        let width: CGFloat = (744 - 34) / 2
        let mini = VStack(alignment: .leading, spacing: 8) {
            UpNextCalendarStrip(days: days, shown: 1, across: 2) { _ in }
            HStack(alignment: .top, spacing: 10) {
                ForEach(days.dropFirst().prefix(2), id: \.index) { day in
                    UpNextCalendarDayColumn(day: day, names: list.names).frame(width: width)
                }
            }
        }
        .padding(12)
        .frame(width: 744, alignment: .leading)
        let miniPNG = try #require(LessonTimePictures.png(mini, scheme: .light, background: Garden.paper))
        try save(miniPNG, "Calendar - iPad mini upright")
        #expect(days.first?.isDone == true)
        #expect(days.dropFirst().allSatisfy { !$0.away.isEmpty })
    }
}
