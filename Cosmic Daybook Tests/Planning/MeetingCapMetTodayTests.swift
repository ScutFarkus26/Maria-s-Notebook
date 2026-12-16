import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Bug hunt 2026-12-15: a met child's booking is deleted, so the day's three
/// held meetings refilled from the backlog each time three were met. The
/// overdue children already met today count against the three.
@MainActor
@Suite("Meeting cap counts today's meetings")
struct MeetingCapMetTodayTests {

    private func meeting(_ student: CDStudent, on date: Date, in context: NSManagedObjectContext) {
        let meeting = CDStudentMeeting(context: context)
        meeting.studentID = student.id?.uuidString ?? ""
        meeting.date = date
        meeting.completed = true
    }

    @Test("A child overdue coming into today and met today counts; one met recently doesn't")
    func countsOverdueMetToday() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let calendar = AppCalendar.shared
        let today = calendar.startOfDay(for: Date())
        let noon = try #require(calendar.date(byAdding: .hour, value: 12, to: today))
        let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: today))
        // Never met before: overdue coming into today.
        let ava = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava")
        meeting(ava, on: noon, in: context)
        // Met yesterday too: not overdue this morning.
        let ben = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ben")
        meeting(ben, on: yesterday, in: context)
        meeting(ben, on: noon, in: context)
        // Overdue but not met yet: not counted.
        _ = CoreDataTestHelpers.seedStudent(in: context, firstName: "Cleo")
        try context.save()

        #expect(MeetingRequests.overdueAlreadyMet(on: today, in: context, calendar: calendar) == 1)
        #expect(MeetingRequests.overdueAlreadyMet(on: yesterday, in: context, calendar: calendar) == 1)
    }
}
