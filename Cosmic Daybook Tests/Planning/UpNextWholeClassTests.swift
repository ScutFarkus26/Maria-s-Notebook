import Foundation
import Testing
@testable import CosmicDaybook

/// Whole class for now (plan "Library essentials", decision 2): a strand
/// switched to it has its next lesson planned as one card for every child who
/// hasn't had it: one big group, each child's lesson for its half day
/// (2026-12-11), leaving an absent child to have it another day.
@Suite("Up next: whole class for now")
struct UpNextWholeClassTests {

    private let names = ["Ava", "Bea", "Cai", "Dov", "Eli", "Fay", "Gil"]

    /// Seven children; Math's Intro strand switched to whole class; each
    /// child also follows Fractions in Math and Lines in Geometry.
    private func fixture() -> UpNextFixture {
        var fixture = UpNextFixture(children: names)
        fixture.strand("Math", "Intro", count: 4, wholeClass: true)
        fixture.strand("Math", "Fractions", count: 4)
        fixture.strand("Geometry", "Lines", count: 4)
        for child in names {
            fixture.current(child, .math, "Fractions")
            fixture.current(child, .geometry, "Lines")
        }
        return fixture
    }

    @Test("One card for every child, counted once, and the day still has room for others")
    func oneCardCountedOnce() throws {
        var fixture = fixture()

        let result = UpNextEngine.plan(fixture.input)
        let picks = result.today.picks

        let card = try #require(picks.first { $0.isWholeClass })
        #expect(card.lessonID == "Intro-1")
        #expect(Set(card.children) == Set(names))
        // The card, and Lines-1 for the seven in two even groups.
        #expect(picks.count == 3)
        // Math is filled for everyone, so the other lesson is Geometry, in
        // the other half: each child's second.
        let other = try #require(picks.first { !$0.isWholeClass })
        #expect(other.subject == .geometry)
        #expect(!picks.contains { $0.lessonID.hasPrefix("Fractions") })
    }

    @Test("A child who is away is left off, and has it the next school day")
    func absentChildCarries() throws {
        var fixture = fixture()
        fixture.input.absent[UpNextFixture.day(0)] = ["Bea"]

        let result = UpNextEngine.plan(fixture.input)

        let today = try #require(result.today.picks.first { $0.isWholeClass })
        #expect(!today.children.contains("Bea"))
        #expect(today.children.count == 6)
        let tomorrow = try #require(result.preview.first?.picks.first { $0.lessonID == "Intro-1" })
        #expect(tomorrow.children == ["Bea"])
        #expect(tomorrow.isWholeClass)
    }

    @Test("A child who has had the lesson isn't on its card")
    func hadItAlready() throws {
        var fixture = fixture()
        fixture.give("Cai", "Intro-1", on: -10)

        let result = UpNextEngine.plan(fixture.input)

        let card = try #require(result.today.picks.first { $0.lessonID == "Intro-1" })
        #expect(!card.children.contains("Cai"))
        #expect(card.children.count == 6)
    }

    @Test("No wait for the card: the class had the subject yesterday, the card is today")
    func noWaitForTheCard() {
        var fixture = fixture()
        for child in names { fixture.give(child, "Fractions-1", on: -1) }

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.contains { $0.isWholeClass })
    }

    @Test("A saved Whole class subject mode reads as In order: the card is still planned")
    func savedWholeClassModeStillPlans() {
        var fixture = fixture()
        fixture.settings.modes[.math] = .wholeClass

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.contains { $0.isWholeClass && $0.subject == .math })
    }

    @Test("The card is each child's lesson for its half: none of its children has another there")
    func cardIsTheirLesson() throws {
        let result = UpNextEngine.plan(fixture().input)
        let card = try #require(result.today.picks.first { $0.isWholeClass })
        let sameHalf = result.today.picks.filter { !$0.isWholeClass && $0.half == card.half }
        #expect(sameHalf.allSatisfy { Set($0.children).isDisjoint(with: card.children) })
    }

    @Test("A whole-class plan already on today's calendar is their lesson; Geometry follows as a second")
    func plannedCardKeepsDaysFree() throws {
        var fixture = fixture()
        fixture.input.plans = [UpNextPlan(id: "plan", lessonID: "Intro-1", day: UpNextFixture.day(0), children: names)]

        let result = UpNextEngine.plan(fixture.input)

        let card = try #require(result.today.picks.first { $0.planID == "plan" })
        #expect(card.isWholeClass)
        #expect(result.today.picks.count == 3)
        #expect(result.today.picks.contains { $0.subject == .geometry })
    }
}
