import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// State layer review 2026-11-22, items 14 and 21 on a child's Notes tab: the
/// notes on presentations and the lesson names come from fetches narrowed by
/// a predicate, with the same rows the whole-table fetches gave, and a
/// meeting's rows keep their ids from one load to the next.
@MainActor
@Suite("Student Notes tab fetches and row ids (state layer 14, 21)")
struct StudentNotesStateLayerTests {

    private func tab(for student: CDStudent, in context: NSManagedObjectContext) -> StudentNotesViewModel {
        StudentNotesViewModel(student: student, viewContext: context, saveCoordinator: .preview)
    }

    /// What the tab showed for notes on presentations before the predicate:
    /// every note on a presentation, kept when the presentation names her and
    /// the note is about her.
    private func oldPresentationNoteIDs(
        for student: CDStudent, in context: NSManagedObjectContext
    ) throws -> Set<UUID> {
        let studentID = try #require(student.id)
        let request = CDFetchRequest(CDNote.self)
        request.predicate = NSPredicate(format: "lessonAssignment != nil")
        return Set(context.safeFetch(request).compactMap { note -> UUID? in
            guard let pres = note.lessonAssignment,
                  pres.studentIDs.contains(studentID.uuidString),
                  note.isAbout(studentID, .everything) else { return nil }
            return note.id
        })
    }

    @Test("Notes on presentations: the same rows as the whole-table fetch, with the lesson's name")
    func presentationNotesMatch() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let ada = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada")
        let bea = CoreDataTestHelpers.seedStudent(in: context, firstName: "Bea")
        let adaID = try #require(ada.id)
        let beaID = try #require(bea.id)
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Golden Beads")
        let both = PresentationFactory.makePresented(lesson: lesson, students: [ada, bea], context: context)
        let beaOnly = PresentationFactory.makePresented(lesson: lesson, students: [bea], context: context)

        func note(_ body: String, on pres: CDLessonAssignment, scope: NoteScope) -> CDNote {
            let note = CoreDataTestHelpers.seedNote(in: context, body: body)
            note.scope = scope
            note.lessonAssignment = pres
            return note
        }
        let hers = note("Ada counted to 1000.", on: both, scope: .student(adaID))
        let group = note("They built the cube.", on: both, scope: .students([adaID, beaID]))
        let wholeClass = note("Everyone listened.", on: both, scope: .all)
        let notHers = note("Bea alone.", on: both, scope: .student(beaID))
        let otherPresentation = note("Bea again.", on: beaOnly, scope: .all)
        #expect(CoreDataTestHelpers.save(context))

        let shown = tab(for: ada, in: context).items.filter { $0.source == .presentation }
        let expected = try oldPresentationNoteIDs(for: ada, in: context)
        #expect(Set(shown.map(\.id)) == expected)
        #expect(expected == Set([hers.id, group.id, wholeClass.id].compactMap { $0 }))
        #expect(!expected.contains(try #require(notHers.id)))
        #expect(!expected.contains(try #require(otherPresentation.id)))
        #expect(shown.allSatisfy { $0.contextText == "Golden Beads" })
    }

    @Test("Notes on work are labeled with the work's lesson")
    func workNotesNameTheLesson() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let ada = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada")
        let adaID = try #require(ada.id)
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Bead Chains")
        _ = CoreDataTestHelpers.seedLesson(in: context, name: "Another Lesson")
        let work = CoreDataTestHelpers.seedWorkModel(
            in: context, title: "Chains", studentID: adaID, lessonID: try #require(lesson.id)
        )
        let untitled = CoreDataTestHelpers.seedWorkModel(in: context, title: "Own Title", studentID: adaID)
        for target in [work, untitled] {
            let note = CoreDataTestHelpers.seedNote(in: context, body: "Practiced.")
            note.scope = .student(adaID)
            note.work = target
        }
        #expect(CoreDataTestHelpers.save(context))

        let labels = tab(for: ada, in: context).items.filter { $0.source == .work }.map(\.contextText)
        #expect(labels.sorted() == ["Bead Chains", "Own Title"])
    }

    @Test("A meeting's four rows keep the same ids across loads, each pointing at the meeting")
    func meetingRowIDsAreStable() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let ada = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada")
        let meeting = CDStudentMeeting(context: context)
        let meetingID = UUID()
        meeting.id = meetingID
        meeting.studentID = try #require(ada.id).uuidString
        meeting.date = Date()
        meeting.reflection = "Liked the bead frame."
        meeting.focus = "Finish the chains."
        meeting.requests = "More time outside."
        meeting.guideNotes = "Check in Friday."
        #expect(CoreDataTestHelpers.save(context))

        let model = tab(for: ada, in: context)
        let first = model.items.filter { $0.source == .meeting }
        model.fetchAllNotes()
        let second = model.items.filter { $0.source == .meeting }

        #expect(first.count == 4)
        #expect(Set(first.map(\.id)).count == 4)
        #expect(Set(first.map(\.id)) == Set(second.map(\.id)))
        #expect(first.allSatisfy { $0.associatedID == meetingID })
        #expect(!first.contains { $0.id == meetingID })
    }
}
