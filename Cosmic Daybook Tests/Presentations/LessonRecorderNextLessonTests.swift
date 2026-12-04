import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Plan "Lessons essentials", step 7: the one next-lesson rule. What is
/// queued after a record is the lesson Up next's line names: Up next's
/// "not a lesson" marks are stepped over, and a child who already had it
/// gets nothing queued.
@Suite("Lesson recorder: the next-lesson rule")
@MainActor
struct LessonRecorderNextLessonTests {

    private func plans(for lesson: CDLesson, in context: NSManagedObjectContext) throws -> [CDLessonAssignment] {
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(format: "lessonID == %@", try #require(lesson.id).uuidString)
        return context.safeFetch(request).filter { !$0.isDeleted }
    }

    @Test("A lesson marked 'not a lesson' is stepped over; a child who had the next one gets none")
    func skipsNotALessonAndHadIt() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let first = CoreDataTestHelpers.seedLesson(in: context, name: "Lines", area: "Geometry", sequence: "Lines")
        first.orderInSequence = 1
        let note = CoreDataTestHelpers.seedLesson(in: context, name: "Note", area: "Geometry", sequence: "Lines")
        note.orderInSequence = 2
        let next = CoreDataTestHelpers.seedLesson(in: context, name: "Rays", area: "Geometry", sequence: "Lines")
        next.orderInSequence = 3
        let ava = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava")
        let ben = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ben")
        let benID = try #require(ben.id)
        // Ben had Rays last month.
        let earlier = PresentationFactory.makeDraft(lesson: next, students: [ben], context: context)
        earlier.markPresented(at: try #require(AppCalendar.shared.date(byAdding: .day, value: -30, to: Date())))
        try context.save()

        let queued = LessonRecorder.queueNextLesson(
            after: first, for: [try #require(ava.id), benID], lessons: nil,
            skipping: [try #require(note.id).uuidString], context: context
        )

        #expect(queued?.lessonID == next.id?.uuidString)
        #expect(queued?.resolvedStudentIDs == [try #require(ava.id)])
        #expect(queued?.scheduledFor == nil)
        #expect(try plans(for: note, in: context).isEmpty)
    }

    @Test("A note for the guide (isTeacherNote) is stepped over without any Up next mark")
    func skipsTeacherNote() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let first = CoreDataTestHelpers.seedLesson(in: context, name: "Lines", area: "Geometry", sequence: "Lines")
        first.orderInSequence = 1
        let note = CoreDataTestHelpers.seedLesson(in: context, name: "Note", area: "Geometry", sequence: "Lines")
        note.orderInSequence = 2
        note.isTeacherNote = true
        let next = CoreDataTestHelpers.seedLesson(in: context, name: "Rays", area: "Geometry", sequence: "Lines")
        next.orderInSequence = 3
        let ava = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava")
        try context.save()

        let queued = LessonRecorder.queueNextLesson(
            after: first, for: [try #require(ava.id)], lessons: nil, skipping: [], context: context
        )
        #expect(queued?.lessonID == next.id?.uuidString)
        #expect(try plans(for: note, in: context).isEmpty)
    }

    @Test("With nobody left to plan, nothing is queued")
    func nothingWhenEveryoneHadIt() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let first = CoreDataTestHelpers.seedLesson(in: context, name: "Lines", area: "Geometry", sequence: "Lines")
        first.orderInSequence = 1
        let next = CoreDataTestHelpers.seedLesson(in: context, name: "Rays", area: "Geometry", sequence: "Lines")
        next.orderInSequence = 2
        let ava = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava")
        let earlier = PresentationFactory.makeDraft(lesson: next, students: [ava], context: context)
        earlier.markPresented(at: try #require(AppCalendar.shared.date(byAdding: .day, value: -3, to: Date())))
        try context.save()

        let queued = LessonRecorder.queueNextLesson(
            after: first, for: [try #require(ava.id)], lessons: nil, skipping: [], context: context
        )
        #expect(queued == nil)
    }
}
