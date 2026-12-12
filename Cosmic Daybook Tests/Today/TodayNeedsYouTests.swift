import Foundation
import Testing
@testable import CosmicDaybook

/// `TodayNeedsYou`: the rows of Today's Needs you card (plan "Today in two
/// halves", step 1). Plain values in, rows out.
@Suite("Today Needs you card")
struct TodayNeedsYouTests {

    @Test("Nothing to say means no rows, so the card hides")
    func emptyInputHasNoRows() {
        let rows = TodayNeedsYou.rows(TodayNeedsYou.Input())
        #expect(rows.isEmpty)
        #expect(TodayNeedsYou.count(rows: rows, flags: 0, notToday: 0) == 0)
    }

    @Test("Unanswered lessons are one row that opens the sweep, earlier days and today added up")
    func unansweredIsOneRow() throws {
        var input = TodayNeedsYou.Input()
        input.unansweredEarlier = 6
        input.unansweredToday = 2
        let row = try #require(TodayNeedsYou.rows(input).first)
        #expect(row.title == "8 lessons not answered")
        #expect(row.detail == "6 from earlier days, 2 from today")
        #expect(row.button == "Answer")
        #expect(row.action == .sweep)
    }

    @Test("The doesn't-fit line gets Trim; the clash lines fold into one counted row with Fix")
    func timeAndClashesAreSeparate() {
        var input = TodayNeedsYou.Input()
        input.dayCheckLines = [
            "2 of today's lessons don't fit before clean-up.",
            "Maya S has two lessons in the morning: Fractions 2 and Style.",
            "Noa A is at Hebrew during Webbing."
        ]
        let rows = TodayNeedsYou.rows(input)
        #expect(rows.map(\.id) == ["time", "clashes"])
        #expect(rows[0].button == "Trim")
        #expect(rows[0].action == .weekGrid)
        #expect(rows[1].title == "2 clashes")
        #expect(rows[1].detail?.split(separator: "\n").count == 2)
        #expect(rows[1].action == .weekGrid)
    }

    @Test("The day check's own doesn't-fit line is the one Needs you recognizes")
    func timeLineMatchesTheDayCheck() {
        let lines = UpNextDayCheck.lines(lessons: [], notFitting: 0, away: .empty, name: { $0 })
        #expect(lines.isEmpty)
        let lesson = UpNextDayCheck.Lesson(name: "Webbing", children: ["A"], start: nil, half: nil)
        let over = UpNextDayCheck.lines(lessons: [lesson, lesson], notFitting: 1, away: .empty, name: { $0 })
        #expect(over.first.map(UpNextDayCheck.isTimeLine) == true)
        #expect(UpNextDayCheck.isTimeLine("Maya S has two lessons in the morning: A and B.") == false)
    }

    @Test("Children with no strand are counted once across subjects")
    func noStrandCountsEachChildOnce() throws {
        var input = TodayNeedsYou.Input()
        input.noStrand = [
            TodayNeedsYou.NoStrand(subject: "Math", children: ["A", "B", "C"]),
            TodayNeedsYou.NoStrand(subject: "Geometry", children: ["C", "D"])
        ]
        let row = try #require(TodayNeedsYou.rows(input).first)
        #expect(row.title == "4 children with no strand in Math or Geometry")
        #expect(row.button == "Pick")
    }

    @Test("Waiting on the Mac is a note, not a warning, and doesn't count")
    func waitingOnMacIsANote() {
        var input = TodayNeedsYou.Input()
        input.waitingOnMac = UpNextTodayModel.waitingOnMacLine
        let rows = TodayNeedsYou.rows(input)
        #expect(rows.count == 1)
        #expect(rows[0].kind == .note)
        #expect(rows[0].button == nil)
        #expect(TodayNeedsYou.count(rows: rows, flags: 0, notToday: 0) == 0)
    }

    @Test("The heading counts warnings, Up next's questions, and Not today once")
    func headingCount() {
        var input = TodayNeedsYou.Input()
        input.unansweredEarlier = 3
        input.unplacedLine = "2 picks are not on the calendar yet."
        let rows = TodayNeedsYou.rows(input)
        #expect(TodayNeedsYou.count(rows: rows, flags: 2, notToday: 3) == 5)
    }
}
