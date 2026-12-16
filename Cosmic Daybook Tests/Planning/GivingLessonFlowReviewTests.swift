// GivingLessonFlowReviewTests.swift
// The review fixes to the giving-a-lesson flow (2026-12-13): Got it clears
// an older Shaky, Finish on the child's page puts her plan back when
// cancelled, Present again's key-value copy goes with Undo, a Not ready note
// with no plan to hold it, More practice work made the one way, Started
// counting only today, and More support following the check-in rule.

import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

@Suite("Giving a lesson: review fixes")
@MainActor
struct GivingLessonFlowReviewTests {

    private struct Fixture {
        let context: NSManagedObjectContext
        let coordinator: SaveCoordinator
        let lesson: CDLesson
        let students: [CDStudent]
        let ids: [UUID]
        let plan: CDLessonAssignment
        let today: Date
    }

    private func makeFixture() throws -> Fixture {
        let context = try CoreDataTestHelpers.makeContext()
        let coordinator = SaveCoordinator()
        coordinator.suppressAlerts = true
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Lines", area: "Geometry", sequence: "Lines")
        lesson.orderInSequence = 2
        let students = ["Ava", "Ben", "Cleo"].map { CoreDataTestHelpers.seedStudent(in: context, firstName: $0) }
        let today = AppCalendar.startOfDay(Date())
        let plan = PresentationFactory.makeScheduled(
            lesson: lesson, students: students, scheduledFor: today, context: context
        )
        try context.save()
        return Fixture(
            context: context, coordinator: coordinator, lesson: lesson, students: students,
            ids: try students.map { try #require($0.id) }, plan: plan, today: today
        )
    }

    private func children(_ fixture: Fixture) -> [UpNextRecordChild] {
        fixture.ids.enumerated().map {
            UpNextRecordChild(id: $0.element.uuidString, name: "Child \($0.offset)", checkFirst: nil, isAbsent: false)
        }
    }

    // MARK: - Got it clears Shaky (finding 2)

    @Test("Got it on the sheet clears an older Shaky on the same lesson")
    func gotItClearsShaky() throws {
        let fixture = try makeFixture()
        let ava = fixture.ids[0]
        let ledger = UpNextLedger.inMemory()
        let lessonID = try #require(fixture.lesson.id).uuidString.uppercased()

        var first = LessonRecorder.Choices()
        first.flow.understanding[ava] = .shaky
        first.flow.ledger = ledger
        try LessonRecorder.give(
            fixture.plan, on: fixture.today, choices: first,
            context: fixture.context, saveCoordinator: fixture.coordinator
        )
        #expect(ledger.withRecords(in: fixture.context).shaky(for: ava.uuidString)[lessonID] != nil)
        #expect(
            GivenAnswers.shakyAlready(
                on: fixture.plan, children: children(fixture), ledger: ledger, in: fixture.context
            ) == [ava.uuidString: .shaky],
            "Add Work… opens with her Shaky still marked"
        )

        // Given again, the sheet left at its default (Got it).
        let again = PresentationFactory.makeScheduled(
            lesson: fixture.lesson, students: [fixture.students[0]], scheduledFor: fixture.today,
            context: fixture.context
        )
        let sheetChildren = [UpNextRecordChild(id: ava.uuidString, name: "Ava", checkFirst: nil, isAbsent: false)]
        var second = LessonRecorder.Choices()
        second.flow = GivenAnswers(sheetChildren).recording(sheetChildren, on: nil).flow
        #expect(second.flow.understanding == [ava: .gotIt])
        second.flow.ledger = ledger
        try LessonRecorder.give(
            again, on: fixture.today, choices: second,
            context: fixture.context, saveCoordinator: fixture.coordinator
        )
        #expect(ledger.withRecords(in: fixture.context).shaky(for: ava.uuidString)[lessonID] == nil)
    }

    // MARK: - Cancelling Finish (finding 3)

    @Test("Cancelling Finish puts her own plan back, and a retry adds the notes once")
    func finishSnapshotRestores() throws {
        let fixture = try makeFixture()
        let (ava, ben) = (fixture.students[0], fixture.students[1])
        let friday = try #require(AppCalendar.shared.date(byAdding: .day, value: 4, to: fixture.today))
        let own = PresentationFactory.makeScheduled(
            lesson: fixture.lesson, students: [ava], scheduledFor: friday, context: fixture.context
        )
        own.notes = "Bring the ruler"
        try fixture.context.save()
        let (ids, day, dayOnly, state) = (own.studentIDs, own.scheduledFor, own.scheduledForDay, own.stateRaw)

        let made = GiveLessonPlans.Made(
            lesson: fixture.lesson, students: [ava, ben], day: fixture.today, notes: "Quick"
        )
        let snapshot = GiveLessonPlans.Snapshot(own)
        _ = GiveLessonPlans.planToUse(own, made, context: fixture.context)
        #expect(own.studentIDs.count == 2)
        #expect(own.notes == "Bring the ruler\nQuick")

        #expect(snapshot.restore(in: fixture.context))
        #expect(own.studentIDs == ids)
        #expect(own.scheduledFor == day)
        #expect(own.scheduledForDay == dayOnly)
        #expect(own.stateRaw == state)
        #expect(own.notes == "Bring the ruler")

        _ = GiveLessonPlans.planToUse(own, made, context: fixture.context)
        #expect(own.notes == "Bring the ruler\nQuick", "the retry adds the notes once")
    }

    // MARK: - Present again and Undo (finding 4)

    @Test("Undo takes Present again back out of key-value storage too")
    func presentAgainUndo() throws {
        let fixture = try makeFixture()
        let ben = fixture.ids[1]
        let ledger = UpNextLedger.inMemory()
        let lessonID = try #require(fixture.lesson.id).uuidString
        let older = "SOMEONE|\(lessonID)|2026-12-01|again"
        ledger.write(UpNextLedger.presentAgainKey, [older])

        var choices = LessonRecorder.Choices(outcomes: [ben: .notReady])
        choices.flow.notReadyWhy = [ben: .presentAgain]
        choices.flow.ledger = ledger
        let (_, undo) = try LessonRecorder.give(
            fixture.plan, on: fixture.today, choices: choices,
            context: fixture.context, saveCoordinator: fixture.coordinator
        )
        #expect(ledger.read(UpNextLedger.presentAgainKey).count == 2, "the key-value copy is still written")
        #expect(ledger.withRecords(in: fixture.context).presentAgain()[ben.uuidString]?[lessonID] != nil)

        try LessonRecorder.undo(undo, context: fixture.context, saveCoordinator: fixture.coordinator)
        #expect(ledger.read(UpNextLedger.presentAgainKey) == [older], "only what the Given added goes")
        #expect(ledger.withRecords(in: fixture.context).presentAgain()[ben.uuidString]?[lessonID] == nil)
    }

    // MARK: - A note with no plan (finding 5)

    @Test("A Not ready note is kept on the lesson given when no plan holds her")
    func notReadyNoteWithoutPlan() throws {
        let fixture = try makeFixture()
        let dina = CoreDataTestHelpers.seedStudent(in: fixture.context, firstName: "Dina")
        try fixture.context.save()
        let dinaID = try #require(dina.id)
        var flow = LessonFlowChoices()
        flow.ledger = UpNextLedger.inMemory()
        flow.childNotes[dinaID] = "Watched from the side"
        LessonRecorder.applyNotReady(
            flow, notReady: [dinaID], lesson: fixture.lesson, on: fixture.today,
            given: fixture.plan, context: fixture.context
        )
        let notes = fixture.context.safeFetch(CDFetchRequest(CDNote.self)).filter { !$0.isDeleted }
        let note = try #require(notes.first { $0.body == "Watched from the side" })
        #expect(note.lessonAssignment == fixture.plan)
    }

    // MARK: - More practice work (finding 6)

    @Test("More practice's work is made with its participant and links")
    func morePracticeWorkIsComplete() throws {
        let fixture = try makeFixture()
        let ben = fixture.ids[1]
        var choices = LessonRecorder.Choices(outcomes: [ben: .notReady])
        choices.flow.notReadyWhy = [ben: .morePractice]
        choices.flow.ledger = UpNextLedger.inMemory()
        try LessonRecorder.give(
            fixture.plan, on: fixture.today, choices: choices,
            context: fixture.context, saveCoordinator: fixture.coordinator
        )
        let works = fixture.context.safeFetch(CDFetchRequest(CDWorkModel.self)).filter { !$0.isDeleted }
        let practice = try #require(works.first { $0.studentID == ben.uuidString })
        #expect(practice.kind == .practiceLesson)
        #expect(practice.isNeededFirst)
        #expect(practice.title == "Practice: Lines")
        #expect((practice.participants?.count ?? 0) == 1)
        #expect(practice.assignmentID != nil)
        #expect(practice.presentationID != nil)
    }

    // MARK: - Started today only (finding 7)

    @Test("A start from an earlier day doesn't count as started")
    func startedOnlyToday() throws {
        let fixture = try makeFixture()
        let ledger = UpNextLedger.inMemory()
        let planID = try #require(fixture.plan.id).uuidString
        let yesterday = try #require(AppCalendar.shared.date(byAdding: .day, value: -1, to: Date()))
        ledger.setStarted(yesterday, planID: planID, now: yesterday)
        #expect(LessonFlowStarts.started(fixture.plan, ledger: ledger, now: Date()) == nil)
        #expect(LessonFlowStarts.started(fixture.plan, ledger: ledger, now: yesterday) != nil)

        let now = Date()
        ledger.setStarted(now, planID: planID, now: now)
        #expect(LessonFlowStarts.started(fixture.plan, ledger: ledger, now: now) != nil)
    }

    // MARK: - More support and the check-in rule (finding 8)

    @Test("More support's new day brings earlier practice's check-in before it")
    func moreSupportFollowsCheckInRule() throws {
        let fixture = try makeFixture()
        let cleo = fixture.ids[2]
        let earlier = CoreDataTestHelpers.seedLesson(
            in: fixture.context, name: "Points", area: "Geometry", sequence: "Lines"
        )
        earlier.orderInSequence = 1
        let work = CoreDataTestHelpers.seedWorkModel(
            in: fixture.context, title: "Practice: Points", studentID: cleo, lessonID: try #require(earlier.id)
        )
        if work.id == nil { work.id = UUID() }
        work.kind = .practiceLesson
        work.status = .active
        work.assignedAt = AppCalendar.shared.date(byAdding: .day, value: -10, to: fixture.today)
        work.createdAt = work.assignedAt
        let far = try #require(AppCalendar.shared.date(byAdding: .day, value: 60, to: fixture.today))
        let checkIn = CDWorkCheckIn.make(for: work, on: far, in: fixture.context)
        try fixture.context.save()

        var choices = LessonRecorder.Choices(outcomes: [cleo: .notReady])
        choices.flow.notReadyWhy = [cleo: .moreSupport]
        choices.flow.ledger = UpNextLedger.inMemory()
        try LessonRecorder.give(
            fixture.plan, on: fixture.today, choices: choices,
            context: fixture.context, saveCoordinator: fixture.coordinator
        )
        let supportDay = LessonRecorder.supportDay(after: fixture.today, context: fixture.context)
        let moved = try #require(checkIn.date.map(AppCalendar.startOfDay))
        #expect(moved < supportDay, "checked before she is tried again")
    }

    // MARK: - More support answered on a later day (bug hunt 2026-12-15)

    @Test("More support answered days later plans her from today, never on a day already past")
    func moreSupportAnsweredLaterLandsAhead() throws {
        let fixture = try makeFixture()
        let cleo = fixture.ids[2]
        let monday = try #require(AppCalendar.shared.date(byAdding: .day, value: -10, to: fixture.today))
        var flow = LessonFlowChoices()
        flow.ledger = UpNextLedger.inMemory()
        flow.notReadyWhy[cleo] = .moreSupport
        LessonRecorder.applyNotReady(
            flow, notReady: [cleo], lesson: fixture.lesson, on: monday,
            now: fixture.today, context: fixture.context
        )
        let plans = fixture.context.safeFetch(CDFetchRequest(CDLessonAssignment.self))
            .filter { !$0.isDeleted && $0.resolvedStudentIDs == [cleo] }
        let day = try #require(plans.first?.scheduledFor.map(AppCalendar.startOfDay))
        #expect(day == LessonRecorder.supportDay(after: fixture.today, context: fixture.context))
        #expect(day > fixture.today)
    }
}
