import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Today's one lesson list: each lesson row finds the Up next pick it
/// stands for (by the plan on the calendar), and learns its place in its
/// strand. A lesson outside the line finds none.
extension UpNextTodayModelTests {

    @Test("A lesson row finds its Up next card by its plan; one outside the line finds none")
    func rowFindsItsCard() throws {
        let fixture = try seed()
        let adolescent = CoreDataTestHelpers.seedStudent(
            in: fixture.context, firstName: "Dina", lastName: "Older", level: .adolescent
        )
        let theirs = CoreDataTestHelpers.seedLesson(
            in: fixture.context, name: "Algebra", area: "Math", sequence: "Algebra"
        )
        let other = PresentationFactory.makeDraft(lesson: theirs, students: [adolescent], context: fixture.context)
        other.schedule(onDay: fixture.today)
        #expect(CoreDataTestHelpers.save(fixture.context))

        fixture.model.refresh(context: fixture.context, now: fixture.today)
        let card = try #require(fixture.model.cards.first)
        let plan = try #require(fixture.model.plan(for: card, in: fixture.context))

        #expect(fixture.model.card(for: plan)?.id == card.id)
        #expect(fixture.model.card(for: other) == nil)
        #expect(fixture.model.cardsByPlanID.count == 1)
    }

    @Test("Strand position counts only the strand's lessons: Fractions · 2 of 3")
    func strandPosition() throws {
        let fixture = try seed()
        fixture.model.refresh(context: fixture.context, now: fixture.today)
        let card = try #require(fixture.model.cards.first)

        #expect(fixture.model.strandPosition(lessonID: card.pick.lessonID) == "Fractions · 2 of 3")
        #expect(fixture.model.subject(lessonID: card.pick.lessonID) == .math)
        #expect(fixture.model.strandPosition(lessonID: UUID().uuidString) == nil)
    }

    @Test("With the line off (another day), no row finds a card")
    func lineOffFindsNothing() throws {
        let fixture = try seed()
        fixture.model.refresh(context: fixture.context, now: fixture.today)
        let card = try #require(fixture.model.cards.first)
        let plan = try #require(fixture.model.plan(for: card, in: fixture.context))

        let tomorrow = try CoreDataTestHelpers.day("2026-12-01")
        fixture.model.refreshIfNeeded(context: fixture.context, day: tomorrow, now: fixture.today)

        #expect(!fixture.model.isActive)
        #expect(fixture.model.card(for: plan) == nil)
        #expect(fixture.model.strandPosition(lessonID: card.pick.lessonID) == nil)
    }
}
