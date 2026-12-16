import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Bug hunt 2026-12-15: Or later › Pick a Day… could move a lesson to a
/// weekend or a day off, and This Afternoon was offered after school.
@MainActor
@Suite("Or later picks school days")
struct LessonFlowLaterDayTests {

    @Test("A picked Saturday or day off moves to the next school day")
    func pickedDaySnapsToSchoolDay() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let friday = try CoreDataTestHelpers.day("2026-12-18")
        let saturday = try CoreDataTestHelpers.day("2026-12-19")
        let monday = try CoreDataTestHelpers.day("2026-12-21")
        let tuesday = try CoreDataTestHelpers.day("2026-12-22")
        #expect(LessonFlowLater.day(saturday).day(from: friday, context: context) == monday)
        let off = CDNonSchoolDay(context: context)
        off.date = monday
        try context.save()
        #expect(LessonFlowLater.day(monday).day(from: friday, context: context) == tuesday)
        #expect(LessonFlowLater.day(tuesday).day(from: friday, context: context) == tuesday)
    }

    @Test("This Afternoon is offered until clean-up")
    func thisAfternoonUntilCleanUp() throws {
        let ledger = UpNextLedger.inMemory()
        let day = try CoreDataTestHelpers.day("2026-12-16")
        let one = try #require(AppCalendar.shared.date(byAdding: .hour, value: 13, to: day))
        let four = try #require(AppCalendar.shared.date(byAdding: .hour, value: 16, to: day))
        #expect(LessonFlowLater.offersThisAfternoon(now: one, ledger: ledger))
        #expect(!LessonFlowLater.offersThisAfternoon(now: four, ledger: ledger))
    }
}
