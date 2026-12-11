import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Plan "Up next running list", step 1: our class's lunch, recess and quiet
/// time are added once on a tap, listed by Settings › Schedules, and read by
/// the timing rule as the class's blocks, with one day's start and clean-up.
@Suite("Up next: our class's day")
@MainActor
struct UpNextClassDayTests {

    private func makeContext() throws -> NSManagedObjectContext {
        try CoreDataTestHelpers.makeInMemoryStack().viewContext
    }

    private static func monday() throws -> Date {
        try #require(AppCalendar.shared.date(from: DateComponents(year: 2026, month: 12, day: 14)))
    }

    @Test("Lunch, recess and quiet time are added Monday to Friday, once")
    func addsOnce() throws {
        let context = try makeContext()
        #expect(UpNextClassDay.missingStandardBlocks(in: context) == ["Lunch", "Recess", "Quiet time"])
        #expect(UpNextClassDay.addStandardBlocks(in: context) == 15)
        #expect(UpNextClassDay.missingStandardBlocks(in: context).isEmpty)
        #expect(UpNextClassDay.addStandardBlocks(in: context) == 0)
        let lane = try #require(UpNextClassDay.classLane(in: context))
        #expect(lane.name == "Our class")
    }

    @Test("Settings lists each block once, with its days")
    func weeklyRows() throws {
        let context = try makeContext()
        UpNextClassDay.addStandardBlocks(in: context)
        let rows = UpNextClassDay.weeklyRows(in: context, names: [:], on: try Self.monday())
        #expect(rows.map(\.title) == ["Lunch", "Recess", "Quiet time"])
        #expect(rows.map(\.timeText) == ["11:30–12:30", "12:30–1:00", "1:00–1:30"])
        #expect(rows.allSatisfy { $0.daysText == "Mon–Fri" && $0.who == "Whole class" && $0.isClassBlock })
    }

    @Test("The timing rule reads them as the class's blocks, with the day's own times")
    func timingDays() throws {
        let context = try makeContext()
        UpNextClassDay.addStandardBlocks(in: context)
        let ledger = UpNextLedger.inMemory()
        let monday = try Self.monday()
        ledger.setDayTimes(UpNextLedger.DayTimes(start: 9 * 60, cleanUp: 14 * 60 + 30), on: monday, today: monday)
        let days = UpNextTimingDays.days(from: monday, count: 2, ledger: ledger, in: context)
        try #require(days.count == 2)
        #expect(days[0].classBlocks.map(\.title) == ["Lunch", "Recess", "Quiet time"])
        #expect(days[0].start == 9 * 60)
        #expect(days[0].cleanUp == 14 * 60 + 30)
        #expect(days[1].start == UpNextLedger.DayTimes.standard.start)
        // A lesson at 11:15 steps past all three to 1:30.
        var day = days[0]
        day.start = 11 * 60 + 15
        let result = UpNextTiming.schedule(
            [UpNextTimingItem(id: "1", children: ["A"], length: 30)], days: [day], nowMinute: nil
        )
        #expect(result.item("1")?.start == 13 * 60 + 30)
    }
}
