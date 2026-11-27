// InClassScreenReadersTests.swift
// Domain logic review R7, the screens left over: recorded on Monday that Maya
// leaves Friday, every screen keeps her through Friday. They read the one
// in-class rule (`CDStudent.hasLeft(by:)`), not the stored status alone.

import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

@Suite("Screens read the in-class rule (domain logic R7)")
@MainActor
struct InClassScreenReadersTests {

    @Test("The picker lets her be picked through her last day, and blocks her after it")
    func pickerBlocksOnlyAfterTheLastDay() throws {
        let friday = try CoreDataTestHelpers.day("2026-09-11")
        let maya = StudentPickerCandidate(
            id: UUID(), firstName: "Maya", lastName: "Sela", birthday: nil,
            level: .upper, status: .withdrawn, departedOn: friday
        )

        #expect(maya.enrollmentBlock(on: try CoreDataTestHelpers.day("2026-09-07")) == nil)
        #expect(maya.enrollmentBlock(on: friday.addingTimeInterval(15 * 3_600)) == nil)
        #expect(maya.enrollmentBlock(on: try CoreDataTestHelpers.day("2026-09-12")) == .withdrawn(on: friday))

        let undated = StudentPickerCandidate(
            id: UUID(), firstName: "Rivka", lastName: "Stein", birthday: nil,
            level: .upper, status: .transferred, departedOn: nil
        )
        #expect(undated.enrollmentBlock(on: friday) == .transferred(on: nil), "a departure with no date is out")
    }

    @Test("A lesson's presentation cards keep a child until her last day")
    func journeyCardsKeepHerUntilFriday() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let monday = try CoreDataTestHelpers.day("2026-09-07")
        let maya = CoreDataTestHelpers.seedStudent(
            in: context, firstName: "Maya", enrollmentStatus: .withdrawn,
            dateWithdrawn: try CoreDataTestHelpers.day("2026-09-11")
        )
        let leo = CoreDataTestHelpers.seedStudent(
            in: context, firstName: "Leo", enrollmentStatus: .withdrawn,
            dateWithdrawn: try CoreDataTestHelpers.day("2026-09-04")
        )
        let ada = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada")

        let shown = LessonJourneyTimeline.shownStudents(
            [maya, leo, ada], showTestStudents: true, testStudentNames: "", now: monday
        )
        #expect(shown.map(\.firstName) == ["Maya", "Ada"])

        let afterFriday = LessonJourneyTimeline.shownStudents(
            [maya, leo, ada], showTestStudents: true, testStudentNames: "",
            now: try CoreDataTestHelpers.day("2026-09-14")
        )
        #expect(afterFriday.map(\.firstName) == ["Ada"])
    }

    @Test("Today's follow-up row doesn't mark her as gone before her last day")
    func followUpRowBeforeTheLastDay() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let maya = CoreDataTestHelpers.seedStudent(
            in: context, firstName: "Maya", lastName: "Sela", enrollmentStatus: .withdrawn,
            dateWithdrawn: try CoreDataTestHelpers.day("2026-09-11")
        )
        let mayaID = try #require(maya.id)
        let work = CoreDataTestHelpers.seedWorkModel(in: context, title: "Racks and tubes", studentID: mayaID)
        CDWorkCheckIn.make(for: work, on: try CoreDataTestHelpers.day("2026-09-08"), in: context)
        #expect(CoreDataTestHelpers.save(context))
        let everyone = context.safeFetch(CDFetchRequest(CDStudent.self))

        func row(on selected: String) throws -> WorkCheckInFollowUp {
            let (start, next) = AppCalendar.dayRange(for: try CoreDataTestHelpers.day(selected))
            let fetch = TodayDataFetcher.fetchWorkData(
                day: start, nextDay: next, referenceDate: start, context: context
            )
            let rows = TodayFollowUpLoader.build(
                fetch: fetch, day: start, nextDay: next,
                studentsByID: [:],
                departedStudentsByID: TodayFollowUpLoader.departedStudents(in: everyone),
                levelFilter: .all
            )
            return try #require(rows.first { $0.work === work })
        }

        #expect(try row(on: "2026-09-09").departedStudentIDs.isEmpty, "Wednesday: she is still here")
        #expect(try row(on: "2026-09-14").departedStudentIDs == [mayaID], "the Monday after: she has left")
    }

    @Test("The Class Grid's Three Years columns keep a child whose last day is still to come")
    func curriculumRefFollowsTheRule() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let nextYear = AppCalendar.addingDays(365, to: Date())
        CoreDataTestHelpers.seedStudent(
            in: context, firstName: "Maya", enrollmentStatus: .withdrawn, dateWithdrawn: nextYear
        )
        CoreDataTestHelpers.seedStudent(
            in: context, firstName: "Leo", enrollmentStatus: .withdrawn,
            dateWithdrawn: try CoreDataTestHelpers.day("2025-06-01")
        )
        #expect(CoreDataTestHelpers.save(context))

        let input = CurriculumMapLoader.snapshot(in: context)
        let inClass = Dictionary(uniqueKeysWithValues: input.students.map { ($0.firstName, $0.isEnrolled) })
        #expect(inClass["Maya"] == true)
        #expect(inClass["Leo"] == false)
    }
}
