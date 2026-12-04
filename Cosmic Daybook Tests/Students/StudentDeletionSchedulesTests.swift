import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Deleting a child takes her out of the Schedules on every day: weekly
/// blocks, one-offs, a day's changes and the assistants' bookings (students
/// essentials 2026-12-03, item 3). A classmate on the same rows stays.
@Suite("Student deletion: schedules")
@MainActor
struct StudentDeletionSchedulesTests {

    @Test("Her blocks, changes and bookings lose her; a booking with nobody left goes")
    func deletionLeavesTheSchedules() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let maya = try #require(CoreDataTestHelpers.seedStudent(in: context, firstName: "Maya", lastName: "S").id)
        let ari = try #require(CoreDataTestHelpers.seedStudent(in: context, firstName: "Ari", lastName: "B").id)
        let mayaID = maya.uuidString, ariID = ari.uuidString
        let now = try CoreDataTestHelpers.day("2026-12-01")
        let lane = UUID().uuidString
        let longAgo = try CoreDataTestHelpers.day("2025-09-01")
        let tripDay = try CoreDataTestHelpers.day("2026-10-05")
        let changeDay = try CoreDataTestHelpers.day("2026-09-14")
        let nine: Int = 540, ten: Int = 600, one: Int = 780

        // A weekly block that began long ago (a departure would split it) and a one-off.
        let weekly = TimetableService.insertBlock(
            TimetableBlockValues(startMinute: nine, lengthMinutes: 45, title: "Reading",
                                 studentIDs: [mayaID.lowercased(), ariID]),
            laneID: lane, weekday: .monday, validFrom: longAgo,
            in: context, now: now
        )
        let oneOff = TimetableService.insertBlock(
            TimetableBlockValues(startMinute: one, lengthMinutes: 30, title: "Trip", studentIDs: [mayaID]),
            laneID: lane, onDay: tripDay, in: context, now: now
        )
        let change = CDTimetableChange(context: context)
        change.kind = .changed
        change.day = changeDay
        change.values = TimetableBlockValues(startMinute: ten, lengthMinutes: 45, studentIDs: [ariID, mayaID])
        let shared = CDTimetableBooking(context: context)
        shared.presentationID = UUID().uuidString
        shared.studentIDs = [mayaID, ariID]
        let hersAlone = CDTimetableBooking(context: context)
        hersAlone.presentationID = UUID().uuidString
        hersAlone.studentIDs = [mayaID]
        #expect(CoreDataTestHelpers.save(context))

        let report = StudentDeletion.deleteEverything(for: maya, in: context)
        #expect(CoreDataTestHelpers.save(context))

        #expect(weekly.studentIDs == [ariID])
        #expect(!weekly.isDeleted, "the block stays, edited in place rather than split")
        #expect(weekly.validFrom == longAgo)
        #expect(context.safeFetch(CDFetchRequest(CDTimetableBlock.self)).count == 2, "no split copy")
        #expect(oneOff.studentIDs.isEmpty)
        #expect(!oneOff.isDeleted, "a block with no child is still the teacher's")
        #expect(change.studentIDs == [ariID])
        #expect(shared.studentIDs == [ariID])
        let bookings = context.safeFetch(CDFetchRequest(CDTimetableBooking.self))
        #expect(bookings.count == 1)
        #expect(report.detached["TimetableBlock"] == 2)
        #expect(report.detached["TimetableChange"] == 1)
        #expect(report.detached["TimetableBooking"] == 1)
        #expect(report.deleted["TimetableBooking"] == 1)
    }
}
