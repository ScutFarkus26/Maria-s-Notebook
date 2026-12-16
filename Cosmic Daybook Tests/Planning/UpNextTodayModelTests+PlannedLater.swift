import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

// MARK: - A lesson moved further out than the line reads (bug hunt 2026-12-15)

extension UpNextTodayModelTests {

    @Test("A lesson moved weeks out isn't planned again: her strand waits for it")
    func plannedLaterIsNotPlannedAgain() throws {
        let fixture = try seed()
        let ava = fixture.children[0]
        let avaID = try #require(ava.id)
        let later = try #require(AppCalendar.shared.date(byAdding: .day, value: 21, to: fixture.today))
        let moved = PresentationFactory.makeDraft(lesson: fixture.fractions[1], students: [ava], context: fixture.context)
        moved.schedule(onDay: later)
        #expect(CoreDataTestHelpers.save(fixture.context))

        fixture.model.refresh(context: fixture.context, now: fixture.today)

        let onToday = fixture.context.safeFetch(CDFetchRequest(CDLessonAssignment.self)).filter {
            !$0.isDeleted && !$0.isPresented
                && $0.scheduledFor.map { AppCalendar.shared.isDate($0, inSameDayAs: fixture.today) } == true
        }
        #expect(!onToday.isEmpty, "the others still get theirs")
        #expect(!onToday.contains { $0.resolvedStudentIDs.contains(avaID) })
    }
}

// MARK: - Put back after Not today (bug hunt 2026-12-15)

extension UpNextTodayModelTests {

    @Test("Put back after Not today gives her a lesson today again, and the others no second one")
    func putBackRestoresHerLesson() throws {
        let fixture = try seed()
        let ten = try #require(AppCalendar.shared.date(byAdding: .hour, value: 10, to: fixture.today))
        fixture.model.clock = { ten }
        fixture.model.refresh(context: fixture.context, now: ten)
        let card = try #require(fixture.model.cards.first)
        let ava = id(fixture.children[0])
        func onToday() -> [CDLessonAssignment] {
            fixture.context.safeFetch(CDFetchRequest(CDLessonAssignment.self)).filter {
                !$0.isDeleted && !$0.isPresented
                    && $0.scheduledFor.map { AppCalendar.shared.isDate($0, inSameDayAs: fixture.today) } == true
            }
        }
        try fixture.model.takeOff([ava], from: card, notReady: false, context: fixture.context)
        #expect(!onToday().contains { $0.studentIDs.contains(ava) })

        fixture.model.backToday(ava, context: fixture.context)

        let plans = onToday()
        #expect(plans.filter { $0.studentIDs.contains(ava) }.count == 1)
        for other in fixture.children.dropFirst().map(id) {
            #expect(plans.filter { $0.studentIDs.contains(other) }.count == 1)
        }
    }
}

// MARK: - Not today on Danny's own plan (bug hunt 2026-12-15)

extension UpNextTodayModelTests {

    @Test("Not today on your own plan: she starts as not there when it's recorded, and Finish asks first")
    func notTodayOnOwnPlanIsNotGiven() throws {
        let fixture = try seed()
        let mine = PresentationFactory.makeDraft(
            lesson: fixture.fractions[1], students: fixture.children, context: fixture.context
        )
        mine.schedule(onDay: fixture.today)
        #expect(CoreDataTestHelpers.save(fixture.context))
        fixture.model.refresh(context: fixture.context, now: fixture.today)
        let card = try #require(fixture.model.cards.first)
        let ava = id(fixture.children[0])
        try fixture.model.takeOff([ava], from: card, notReady: false, context: fixture.context)
        #expect(mine.studentIDs.contains(ava), "your plan stays as it is")

        let given = fixture.model.given(
            for: mine, name: { $0.uuidString }, on: fixture.today, context: fixture.context
        )
        #expect(given.children.first { $0.id.uppercased() == ava.uppercased() }?.isAbsent == true)
        #expect(given.children.filter(\.isAbsent).count == 1)

        let map = CoreDataTestHelpers.seedLesson(in: fixture.context, name: "Map", area: "Geography", sequence: "Maps")
        let other = PresentationFactory.makeDraft(lesson: map, students: fixture.children, context: fixture.context)
        other.schedule(onDay: fixture.today)
        let ledger = fixture.model.ledger.withRecords(in: fixture.context)
        #expect(LessonSweep.asksFirst(other, on: fixture.today, ledger: ledger))
        #expect(!LessonSweep.asksFirst(other, on: AppCalendar.shared.date(byAdding: .day, value: 1, to: fixture.today), ledger: ledger))
    }
}
