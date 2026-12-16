// LessonFlowRosterTests.swift
// Adding and removing children on the lesson sheet (`LessonFlowRoster`).

import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

@Suite("Lesson sheet: adding and removing children")
@MainActor
struct LessonFlowRosterTests {

    private struct Fixture {
        let context: NSManagedObjectContext
        let lesson: CDLesson
        let plan: CDLessonAssignment
        let ava: UUID
        let bea: UUID
        let cai: CDStudent
    }

    private func fixture() throws -> Fixture {
        let context = try CoreDataTestHelpers.makeContext()
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Webbing", area: "Language", sequence: "Writing")
        let ava = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava")
        let bea = CoreDataTestHelpers.seedStudent(in: context, firstName: "Bea")
        let cai = CoreDataTestHelpers.seedStudent(in: context, firstName: "Cai")
        let plan = PresentationFactory.makeScheduled(
            lesson: lesson, students: [ava, bea], scheduledFor: AppCalendar.startOfDay(Date()), context: context
        )
        try context.save()
        return Fixture(
            context: context, lesson: lesson, plan: plan,
            ava: try #require(ava.id), bea: try #require(bea.id), cai: cai
        )
    }

    private func openPlans(_ fixture: Fixture) -> [CDLessonAssignment] {
        fixture.context.safeFetch(CDFetchRequest(CDLessonAssignment.self))
            .filter { !$0.isDeleted && !$0.isPresented && $0.lessonID == fixture.plan.lessonID }
    }

    @Test("Removing a child puts her on an undated plan of her own, so she stays in Up next")
    func removeKeepsHer() throws {
        let fixture = try fixture()
        #expect(LessonFlowRoster.remove(fixture.ava, from: fixture.plan, context: fixture.context))
        #expect(fixture.plan.resolvedStudentIDs == [fixture.bea])
        let hers = try #require(openPlans(fixture).first { $0.resolvedStudentIDs == [fixture.ava] })
        #expect(hers.scheduledFor == nil)
    }

    @Test("The last child can't be removed")
    func lastChildStays() throws {
        let fixture = try fixture()
        #expect(LessonFlowRoster.remove(fixture.ava, from: fixture.plan, context: fixture.context))
        #expect(!LessonFlowRoster.remove(fixture.bea, from: fixture.plan, context: fixture.context))
        #expect(fixture.plan.resolvedStudentIDs == [fixture.bea])
    }

    @Test("Adding a child puts her on the lesson and folds in her own plan for it")
    func addFoldsHerPlan() throws {
        let fixture = try fixture()
        let cai = try #require(fixture.cai.id)
        _ = PresentationFactory.makeDraft(lesson: fixture.lesson, students: [fixture.cai], context: fixture.context)
        try fixture.context.save()

        LessonFlowRoster.add([cai], to: fixture.plan, context: fixture.context)
        #expect(Set(fixture.plan.resolvedStudentIDs) == [fixture.ava, fixture.bea, cai])
        #expect(openPlans(fixture).count == 1)
    }

    @Test("Adding a child on a shared plan takes her off it and leaves the others")
    func addTakesHerOffSharedPlan() throws {
        let fixture = try fixture()
        let cai = try #require(fixture.cai.id)
        let dina = CoreDataTestHelpers.seedStudent(in: fixture.context, firstName: "Dina")
        let shared = PresentationFactory.makeDraft(
            lesson: fixture.lesson, students: [fixture.cai, dina], context: fixture.context
        )
        try fixture.context.save()

        LessonFlowRoster.add([cai], to: fixture.plan, context: fixture.context)
        #expect(fixture.plan.resolvedStudentIDs.contains(cai))
        #expect(shared.resolvedStudentIDs == [try #require(dina.id)])
    }
}
