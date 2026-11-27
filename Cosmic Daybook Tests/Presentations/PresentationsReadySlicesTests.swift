import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// State layer review 2026-11-22, item 13: Overdue and Missed are worked out
/// in `update`, not in the section's `body`, and an attendance change is one
/// of the things `update` looks for, so Missed follows a mark without waiting
/// for some other redraw.
@MainActor
@Suite("Presentations Overdue and Missed slices (state layer 13)")
struct PresentationsReadySlicesTests {

    private func update(_ model: PresentationsViewModel, _ context: NSManagedObjectContext) async {
        model.update(
            viewContext: context,
            calendar: AppCalendar.shared,
            inboxOrderRaw: "",
            showTestStudents: true,
            testStudentNamesRaw: "",
            lessons: context.safeFetch(CDFetchRequest(CDLesson.self)),
            students: context.safeFetch(CDFetchRequest(CDStudent.self))
        )
        await model.pendingUpdateTask?.value
    }

    @Test("Missed follows an attendance change on the next update, both ways")
    func missedFollowsAttendance() async throws {
        let stack = try CoreDataTestHelpers.makeInMemoryStack()
        let context = stack.viewContext
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Golden Beads")
        let student = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada")
        let studentID = try #require(student.id)
        let today = AppCalendar.startOfDay(Date())
        let scheduled = PresentationFactory.makeScheduled(
            lesson: lesson, students: [student], scheduledFor: today, context: context
        )
        let scheduledID = try #require(scheduled.id)
        #expect(CoreDataTestHelpers.save(context))

        let model = PresentationsViewModel()
        await update(model, context)
        #expect(model.recentlyMissedLessons.isEmpty)
        let fetchesBefore = model.assignmentFetchCount

        // Marked absent that day: nothing about the lessons changed.
        let record = CoreDataTestHelpers.seedAttendance(in: context, studentID: studentID, date: today.normalizedDay())
        record.status = .absent
        #expect(CoreDataTestHelpers.save(context))
        await update(model, context)
        #expect(model.recentlyMissedLessons.compactMap(\.id) == [scheduledID])
        // The lessons weren't refetched for it.
        #expect(model.assignmentFetchCount == fetchesBefore)

        // And back to present.
        record.status = .present
        #expect(CoreDataTestHelpers.save(context))
        await update(model, context)
        #expect(model.recentlyMissedLessons.isEmpty)
    }

    @Test("Overdue is the ready lessons older than 14 school days, as the section worked it out")
    func overdueMatchesTheReadyFilter() async throws {
        let stack = try CoreDataTestHelpers.makeInMemoryStack()
        let context = stack.viewContext
        let student = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada")
        let fresh = PresentationFactory.makeDraft(
            lesson: CoreDataTestHelpers.seedLesson(in: context, name: "Stamp Game"),
            students: [student], context: context
        )
        let old = PresentationFactory.makeDraft(
            lesson: CoreDataTestHelpers.seedLesson(in: context, name: "Bead Frame", sequence: "Place Value"),
            students: [student], createdAt: Date().addingTimeInterval(-40 * 86_400), context: context
        )
        #expect(CoreDataTestHelpers.save(context))

        let model = PresentationsViewModel()
        await update(model, context)
        let readyIDs = Set(model.readyLessons.compactMap(\.id))
        #expect(readyIDs.isSuperset(of: [fresh.id, old.id].compactMap { $0 }))

        // The filter the section used to run in `body`.
        let expected = model.readyLessons.filter { la in
            LessonAgeHelper.schoolDaysSinceCreation(
                createdAt: la.createdAt ?? Date(), asOf: Date(), using: context
            ) > 14
        }
        #expect(model.overdueReadyLessons.compactMap(\.id) == expected.compactMap(\.id))
        #expect(!model.overdueReadyLessons.contains { $0.id == fresh.id })
        // Forty days back is past 14 school days even counted from a school
        // year that began in September, so the slice isn't empty on both sides.
        #expect(model.overdueReadyLessons.contains { $0.id == old.id })
    }
}
