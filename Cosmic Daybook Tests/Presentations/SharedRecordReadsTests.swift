import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Plan "Lessons essentials", step 7: the shared whole-record index and
/// lesson catalog are kept until an input moves, and a context in the middle
/// of a write always reads its own rows.
@Suite("Shared record reads")
@MainActor
struct SharedRecordReadsTests {

    @Test("The index is kept until the record changes, then read again")
    func indexKeptUntilChange() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Lines", area: "Geometry", sequence: "Lines")
        let ava = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava")
        try context.save()
        let lessonID = try #require(lesson.id).uuidString
        let avaID = try #require(ava.id).uuidString

        #expect(SharedRecordReads.recordIndex(in: context).givenByLesson[lessonID] == nil)

        // An unsaved giving is read, not kept.
        let plan = PresentationFactory.makeDraft(lesson: lesson, students: [ava], context: context)
        plan.markPresented(at: Date())
        #expect(SharedRecordReads.recordIndex(in: context).givenByLesson[lessonID]?[avaID] != nil)

        try context.save()
        #expect(SharedRecordReads.recordIndex(in: context).givenByLesson[lessonID]?[avaID] != nil)

        context.delete(plan)
        try context.save()
        #expect(SharedRecordReads.recordIndex(in: context).givenByLesson[lessonID]?[avaID] == nil)
    }

    @Test("The lesson catalog follows a new lesson and a deleted one")
    func catalogFollowsChanges() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let lines = CoreDataTestHelpers.seedLesson(in: context, name: "Lines", area: "Geometry", sequence: "Lines")
        try context.save()
        #expect(SharedRecordReads.lessons(in: context).map(\.objectID) == [lines.objectID])

        let rays = CoreDataTestHelpers.seedLesson(in: context, name: "Rays", area: "Geometry", sequence: "Lines")
        try context.save()
        #expect(Set(SharedRecordReads.lessons(in: context).map(\.objectID)) == [lines.objectID, rays.objectID])

        context.delete(lines)
        #expect(SharedRecordReads.lessons(in: context).map(\.objectID) == [rays.objectID])
    }
}
