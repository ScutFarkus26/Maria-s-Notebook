import Foundation
import Testing
@testable import CosmicDaybook

/// Up next's Board: this week's lessons by subject and strand, in album
/// order, with given / planned counts (`UpNextStrandBoardGroups`).
@Suite("Up next: board by strand")
@MainActor
struct UpNextStrandBoardTests {
    private static let ava = "6E1C4F0A-0000-4000-8000-0000000000A1"
    private static let ben = "6E1C4F0A-0000-4000-8000-0000000000B2"

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        calendar.firstWeekday = 2
        return calendar
    }

    /// Wednesday 16 December 2026, 9:00.
    private static var today: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 9)) ?? Date()
    }

    private static var weekStart: Date {
        calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
    }

    private static func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: today)) ?? today
    }

    // Math: Multiples (strand 0) M1, M2, M3; Fractions (strand 1) F1.
    // Geometry: Lines (strand 0) G1. History: Timelines H1 (not on the list).
    private static let places: [String: UpNextStrandBoardGroups.Place] = [
        "M1": place("M1", "Math", "Multiples", strand: 0, order: 0),
        "M2": place("M2", "Math", "Multiples", strand: 0, order: 1),
        "M3": place("M3", "Math", "Multiples", strand: 0, order: 2),
        "F1": place("F1", "Math", "Fractions", strand: 1, order: 0),
        "G1": place("G1", "Geometry", "Lines", strand: 0, order: 0),
        "H1": place("H1", "History", "Timelines", strand: 0, order: 0)
    ]

    private static let areaOrder = ["Math", "Geometry", "History"]

    private static func place(
        _ id: String, _ area: String, _ strand: String, strand order: Int64, order lessonOrder: Int64
    ) -> UpNextStrandBoardGroups.Place {
        UpNextStrandBoardGroups.Place(
            name: id, area: area, strandKey: "\(area)-\(strand)", strandName: strand, strandOrder: order,
            order: LessonOrder.Key(orderInSequence: lessonOrder, sortIndex: 0, name: id, id: id)
        )
    }

    private static func row(
        _ lesson: String, _ children: [String], day: Int? = 0, start: Int = 600, given: Bool = false
    ) -> UpNextRunningRow {
        let token = UpNextToken(planID: nil, lessonID: lesson, children: children)
        return UpNextRunningRow(
            token: token, lessonID: lesson, lessonName: lesson, children: token.children,
            childNames: children.joined(separator: ", "), planID: nil, isPinned: false, length: 30,
            timed: UpNextTimedItem(
                id: token.text, dayIndex: day, start: start, end: start + 30,
                state: given ? .given(start: nil, end: start + 30) : .open
            )
        )
    }

    /// Today and the next two days; rows out of album order on purpose.
    private static var list: UpNextRunningList {
        var list = UpNextRunningList()
        list.days = (0..<3).map { UpNextTimingDay(day: day($0), start: 525, cleanUp: 915) }
        list.rows = [
            row("M3", [ava], day: 1, start: 590),
            row("G1", [ben], day: 0, start: 560),
            row("M1", [ava, ben], day: 0, start: 540, given: true),
            row("F1", [ben], day: 2, start: 830),
            row("M2", [ben], day: nil)
        ]
        list.names = [ava: "Ava A", ben: "Ben B"]
        return list
    }

    /// M2 given to Ava on Monday.
    private static var givenEarlier: [UpNextStrandBoardGroups.GivenEarlier] {
        [UpNextStrandBoardGroups.GivenEarlier(
            lessonID: "M2", lessonName: "M2", children: [ava], childNames: "Ava A", day: day(-2)
        )]
    }

    private static func columns(
        _ list: UpNextRunningList, only child: String? = nil, notReady: [String: [String: [Date]]] = [:],
        movedOff: [Date: [UpNextToken]] = [:]
    ) -> [UpNextStrandBoardGroups.Column] {
        let cards = UpNextStrandBoardGroups.cards(
            list: list, givenEarlier: givenEarlier, only: child, notReady: notReady, movedOff: movedOff,
            week: UpNextStrandBoardGroups.Week(start: weekStart, today: today, calendar: calendar)
        )
        return UpNextStrandBoardGroups.columns(cards, places: places, areaOrder: areaOrder)
    }

    @Test("One column per subject with lessons, in the library's order; others left out")
    func subjects() {
        let columns = Self.columns(Self.list)
        #expect(columns.map(\.title) == ["Math", "Geometry"])
    }

    @Test("Each subject's strands under their own heading, in the strands' order")
    func strands() throws {
        let math = try #require(Self.columns(Self.list).first)
        #expect(math.strands.map(\.title) == ["Multiples", "Fractions"])
        #expect(math.strands.last?.cards.map(\.row.lessonID) == ["F1"])
    }

    @Test("Lessons in album order within a strand, whatever the list's order")
    func albumOrder() throws {
        let multiples = try #require(Self.columns(Self.list).first?.strands.first)
        // M2 twice: given to Ava on Monday, then Ben's, not yet timed.
        #expect(multiples.cards.map(\.row.lessonID) == ["M1", "M2", "M2", "M3"])
        #expect(multiples.cards.map(\.when) == ["Given today", "Given Mon", "Later", "Tomorrow ~9:50"])
    }

    @Test("Given / planned counts what was given this week of the subject's lessons")
    func counts() throws {
        let columns = Self.columns(Self.list)
        let math = try #require(columns.first)
        #expect(math.given == 2)
        #expect(math.planned == 5)
        #expect(math.count == "2/5")
        #expect(abs(math.progress - 0.4) < 0.0001)
        #expect(columns.last?.count == "0/1")
    }

    @Test("The student filter applies to the list and to the lessons given earlier")
    func studentFilter() throws {
        let shown = UpNextStudentFilter.list(Self.list, only: Self.ben)
        let columns = Self.columns(shown, only: Self.ben)
        let math = try #require(columns.first)
        // Ben: M1 (given today, with Ava), M2 (later), F1. Not Ava's M2 or M3.
        #expect(math.count == "1/3")
        #expect(math.strands.first?.cards.map(\.row.lessonID) == ["M1", "M2"])
        #expect(columns.map(\.title) == ["Math", "Geometry"])
        let ava = Self.columns(UpNextStudentFilter.list(Self.list, only: Self.ava), only: Self.ava)
        // Ava: M1 (today), M2 (Monday), M3; no Geometry or Fractions.
        #expect(ava.map(\.title) == ["Math"])
        #expect(ava.first?.count == "2/3")
    }

    @Test("A lesson a child wasn't ready for earlier this week, now later, reads Not given")
    func notGiven() throws {
        let marks = [Self.ben.lowercased(): ["f1": [Self.day(-1)]]]
        let math = try #require(Self.columns(Self.list, notReady: marks).first)
        let fractions = try #require(math.strands.last?.cards.first)
        #expect(fractions.status == .notGiven(Self.day(-1)))
        #expect(fractions.when == "Not given yesterday → Fri ~1:50")
        // Last week's mark doesn't count.
        let old = [Self.ben: ["F1": [Self.day(-7)]]]
        let plain = try #require(Self.columns(Self.list, notReady: old).first?.strands.last?.cards.first)
        #expect(plain.status == .planned)
        #expect(plain.when == "Fri ~1:50")
    }

    @Test("A lesson Done for the Day moved off an earlier day this week reads Not given")
    func movedByDoneForDay() throws {
        let token = UpNextToken(planID: nil, lessonID: "F1", children: [Self.ben])
        let moved = [Self.day(-1): [token]]
        let math = try #require(Self.columns(Self.list, movedOff: moved).first)
        let fractions = try #require(math.strands.last?.cards.first)
        #expect(fractions.status == .notGiven(Self.day(-1)))
        #expect(fractions.when == "Not given yesterday → Fri ~1:50")
        // A move from last week, or of another lesson, doesn't count.
        let geometry = UpNextToken(planID: nil, lessonID: "G1", children: [Self.ben])
        let other = [Self.day(-7): [token], Self.day(-1): [geometry]]
        let plain = try #require(Self.columns(Self.list, movedOff: other).first?.strands.last?.cards.first)
        #expect(plain.status == .planned)
    }

    @Test("A lesson the library no longer has goes under Other, last")
    func other() {
        var list = Self.list
        list.rows.append(Self.row("GONE", [Self.ava], day: 0, start: 700))
        let columns = Self.columns(list)
        #expect(columns.map(\.title) == ["Math", "Geometry", "Other"])
        #expect(columns.last?.strands.first?.title == nil)
    }
}
