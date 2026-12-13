// LessonFlowSchedulingTests.swift
// The days the lesson flow works out (plan "Giving a lesson", steps 5 and
// 7): What comes next (her next lesson, its day, and work due the school day
// before), Needed-first work that's late, which wrap-up lessons ask first,
// and lessons given today with no work.

import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

@Suite("Giving a lesson: next lessons and due days")
@MainActor
struct LessonFlowSchedulingTests {

    private struct Strand {
        let context: NSManagedObjectContext
        let first: CDLesson
        let second: CDLesson
        let ava: CDStudent
        let avaID: UUID
        let today: Date
    }

    private func strand(area: String = "Geometry") throws -> Strand {
        let context = try CoreDataTestHelpers.makeContext()
        let first = CoreDataTestHelpers.seedLesson(in: context, name: "Lines", area: area, sequence: "Lines")
        first.orderInSequence = 1
        let second = CoreDataTestHelpers.seedLesson(in: context, name: "Angles", area: area, sequence: "Lines")
        second.orderInSequence = 2
        let ava = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava")
        try context.save()
        return Strand(
            context: context, first: first, second: second, ava: ava, avaID: try #require(ava.id),
            today: AppCalendar.startOfDay(Date())
        )
    }

    private func practice(_ strand: Strand, neededFirst: Bool) throws -> CDWorkModel {
        let work = CoreDataTestHelpers.seedWorkModel(
            in: strand.context, title: "Draw ten lines", studentID: strand.avaID,
            lessonID: try #require(strand.first.id)
        )
        work.kind = .practiceLesson
        work.status = .active
        work.isNeededFirst = neededFirst
        return work
    }

    // MARK: - What comes next

    @Test("What comes next: her next lesson, its day, and her work due the school day before")
    func whatsNext() throws {
        let strand = try strand()
        let day = try #require(AppCalendar.shared.date(byAdding: .day, value: 7, to: strand.today))
        _ = PresentationFactory.makeScheduled(
            lesson: strand.second, students: [strand.ava], scheduledFor: day, context: strand.context
        )
        _ = try practice(strand, neededFirst: true)
        try strand.context.save()

        let lines = LessonWhatsNext.load(
            lesson: strand.first, children: [(strand.avaID, "Ava")], notReady: [:], context: strand.context
        )
        let ava = try #require(lines.first)
        #expect(ava.nextLesson == "Angles")
        #expect(ava.day == AppCalendar.startOfDay(day))
        #expect(ava.dueDay == PracticeCheckInTiming.schoolDay(before: day, in: strand.context))
        #expect(ava.work == ["Draw ten lines (needed first)"])
        #expect(LessonWhatsNext.workLine(ava)?.hasPrefix("Draw ten lines (needed first), due ") == true)
    }

    @Test("A child who wasn't ready shows with why, and no next lesson")
    func whatsNextNotReady() throws {
        let strand = try strand()
        let lines = LessonWhatsNext.load(
            lesson: strand.first, children: [(strand.avaID, "Ava")], notReady: [strand.avaID: .moreSupport],
            context: strand.context
        )
        #expect(lines.first?.isNotReady == true)
        #expect(lines.first?.notReady == .moreSupport)
        #expect(lines.first?.nextLesson == nil)
        #expect(LessonWhatsNext.dayLine(nil) == "Not on a day yet")
    }

    // MARK: - Needed first, late

    @Test("Needed-first work still open by its due day is late, with a later day proposed")
    func neededFirstLate() throws {
        let strand = try strand()
        _ = PresentationFactory.makeScheduled(
            lesson: strand.second, students: [strand.ava], scheduledFor: strand.today, context: strand.context
        )
        _ = try practice(strand, neededFirst: true)
        try strand.context.save()

        let late = NeededFirstWatch.late(today: strand.today, in: strand.context)
        let item = try #require(late.first)
        #expect(late.count == 1)
        #expect(item.lessonDay == strand.today)
        #expect(item.proposedDay > strand.today)
        #expect(item.line.contains("isn't done, and it's needed first"))
    }

    @Test("Work that isn't Needed first, or whose lesson is far off, isn't late")
    func notLate() throws {
        let strand = try strand()
        let far = try #require(AppCalendar.shared.date(byAdding: .day, value: 14, to: strand.today))
        _ = PresentationFactory.makeScheduled(
            lesson: strand.second, students: [strand.ava], scheduledFor: far, context: strand.context
        )
        _ = try practice(strand, neededFirst: true)
        try strand.context.save()
        #expect(NeededFirstWatch.late(today: strand.today, in: strand.context).isEmpty)
    }

    @Test("Practice on a lesson planned again for her leads to that lesson")
    func retryDay() throws {
        let strand = try strand()
        let day = try #require(AppCalendar.shared.date(byAdding: .day, value: 3, to: strand.today))
        _ = PresentationFactory.makeScheduled(
            lesson: strand.first, students: [strand.ava], scheduledFor: day, context: strand.context
        )
        try strand.context.save()
        let found = NeededFirstWatch.lessonDay(
            after: try #require(strand.first.id).uuidString, for: strand.avaID, from: strand.today,
            sequences: WorkToShowFirst.Sequences(lessons: [strand.first, strand.second]), in: strand.context
        )
        #expect(found == AppCalendar.startOfDay(day))
    }

    // MARK: - Wrap-up

    @Test("Math and Language ask first; another subject asks only after a Not ready mark")
    func asksFirst() throws {
        let math = try strand(area: "Math")
        let mathPlan = PresentationFactory.makeScheduled(
            lesson: math.first, students: [math.ava], scheduledFor: math.today, context: math.context
        )
        #expect(LessonSweep.asksFirst(mathPlan, ledger: .inMemory()))

        let geometry = try strand()
        let plan = PresentationFactory.makeScheduled(
            lesson: geometry.first, students: [geometry.ava], scheduledFor: geometry.today, context: geometry.context
        )
        let ledger = UpNextLedger.inMemory()
        #expect(!LessonSweep.asksFirst(plan, ledger: ledger))
        ledger.markNotReady(
            childID: geometry.avaID.uuidString, lessonID: try #require(geometry.first.id).uuidString,
            on: geometry.today
        )
        #expect(LessonSweep.asksFirst(plan, ledger: ledger))
    }

    @Test("Lessons given today with no work are offered Add work; with work they aren't")
    func givenWithoutWork() throws {
        let strand = try strand()
        _ = PresentationFactory.makePresented(
            lesson: strand.first, students: [strand.ava], presentedAt: strand.today, context: strand.context
        )
        let withWork = PresentationFactory.makePresented(
            lesson: strand.second, students: [strand.ava], presentedAt: strand.today, context: strand.context
        )
        let work = try practice(strand, neededFirst: false)
        work.presentationID = withWork.id?.uuidString
        try strand.context.save()

        let rows = LessonSweep.givenWithoutWork(today: strand.today, name: { _ in "Ava" }, context: strand.context)
        #expect(rows.map(\.lessonName) == ["Lines"])
    }
}
