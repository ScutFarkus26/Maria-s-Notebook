import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// A new child starts at Upper (students essentials 2026-12-03, item 11): the
/// class has been upper elementary and adolescent since Lower transferred out.
@Suite("New student level default")
@MainActor
struct NewStudentLevelDefaultTests {

    @Test("A new student record starts at Upper")
    func newRecordIsUpper() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let student = CDStudent(context: context)
        #expect(student.level == .upper)
        #expect(student.levelRaw == "Upper")
    }

    @Test("The repository's create starts a child at Upper unless told otherwise")
    func repositoryDefaultIsUpper() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let repository = StudentRepository(context: context)
        let birthday = try CoreDataTestHelpers.day("2016-03-01")
        let plain = repository.createStudent(firstName: "Ada", lastName: "Bloom", birthday: birthday)
        let older = repository.createStudent(
            firstName: "Bea", lastName: "Bloom", birthday: birthday, level: .adolescent
        )
        #expect(plain.level == .upper)
        #expect(older.level == .adolescent)
    }

    @Test("Add Student's form starts at Upper, with no enrollment change")
    func addFormStartsAtUpper() {
        let draft = StudentProfileDraft()
        #expect(draft.level == .upper)
        #expect(draft.enrollmentStatus == .enrolled)
        #expect(draft.dateDeparted == nil)
        #expect(!draft.canSave)
        #expect(StudentProfileDraft(firstName: "Ada", lastName: " Marsh ").canSave)
        #expect(!StudentProfileDraft(firstName: "Ada", lastName: "  ").canSave)
    }

    @Test("A stored level the app doesn't know still reads as Lower")
    func unknownRawStillReadsLower() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let student = CDStudent(context: context)
        student.levelRaw = ""
        #expect(student.level == .lower)
    }
}
