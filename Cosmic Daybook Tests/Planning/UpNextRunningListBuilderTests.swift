import Foundation
import Testing
@testable import CosmicDaybook

/// Plan "Up next running list", step 4: the page's list from the picks and marks.
@Suite("Up next: the running list")
@MainActor
struct UpNextRunningListBuilderTests {

    private let calendar = AppCalendar.shared

    private func day(_ dayOfMonth: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: dayOfMonth)))
    }

    private func at(_ dayOfMonth: Int, _ hour: Int, _ minute: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(
            year: 2026, month: 12, day: dayOfMonth, hour: hour, minute: minute
        )))
    }

    private func pick(_ lesson: String, _ child: String, plan: String? = nil, givenAt: Date? = nil)
        -> UpNextRunningListBuilder.Pick {
        .init(
            lessonID: lesson, lessonName: lesson, children: [child], childNames: child, planID: plan, givenAt: givenAt
        )
    }

    private func days() throws -> [UpNextTimingDay] {
        try [14, 15].map { UpNextTimingDay(day: try day($0), start: 525, cleanUp: 915) }
    }

    @Test("Times run in list order from now, and the saved order wins")
    func savedOrder() throws {
        let ledger = UpNextLedger.inMemory()
        let picks = [pick("L1", "A"), pick("L2", "B")]
        ledger.setListOrder([
            UpNextToken(planID: nil, lessonID: "L2", children: ["B"]),
            UpNextToken(planID: nil, lessonID: "L1", children: ["A"])
        ])
        let list = UpNextRunningListBuilder.build(
            picks: picks, ledger: ledger, days: try days(), now: try at(14, 9, 0), calendar: calendar
        )
        #expect(list.rows.map(\.lessonID) == ["L2", "L1"])
        #expect(list.rows.map(\.timed.start) == [540, 570])
        #expect(list.rows.allSatisfy { $0.timed.isEstimate })
    }

    @Test("A given lesson sits where it happened; a started one holds the rest")
    func givenAndStarted() throws {
        let ledger = UpNextLedger.inMemory()
        let given = UUID().uuidString
        let started = UUID().uuidString
        ledger.setStarted(try at(14, 9, 40), planID: started)
        let picks = [
            pick("L1", "A", plan: given, givenAt: try at(14, 9, 30)),
            pick("L2", "B", plan: started),
            pick("L3", "C")
        ]
        let list = UpNextRunningListBuilder.build(
            picks: picks, ledger: ledger, days: try days(), now: try at(14, 9, 50), calendar: calendar
        )
        #expect(list.rows[0].isGiven)
        #expect(list.rows[0].timed.end == 570)
        #expect(list.rows[1].isStarted)
        #expect(list.rows[1].timed.start == 580)
        #expect(list.rows[2].timed.start == 610)
        #expect(UpNextRunningWords.time(of: list.rows[1].timed) == "9:40")
        #expect(UpNextRunningWords.time(of: list.rows[2].timed) == "~10:10")
    }

    @Test("What doesn't fit today goes first tomorrow, after the ends-here line")
    func carriesOver() throws {
        let ledger = UpNextLedger.inMemory()
        let picks = (1...3).map { pick("L\($0)", "C\($0)") }
        let list = UpNextRunningListBuilder.build(
            picks: picks, ledger: ledger, days: try days(), now: try at(14, 14, 30), calendar: calendar
        )
        #expect(list.rows.map(\.timed.dayIndex) == [0, 0, 1])
        #expect(list.firstDayEndsBefore == 2)
        #expect(list.todayOpen.count == 2)
        #expect(list.extras.map(\.lessonID) == ["L3"])
        #expect(list.rows(onDay: 1).map(\.lessonID) == ["L3"])
    }
}
