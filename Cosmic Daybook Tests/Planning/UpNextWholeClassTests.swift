import Foundation
import Testing
@testable import CosmicDaybook

/// Whole class for now (plan "Library essentials", decision 2): a strand
/// switched to it has its next lesson planned as one card for every child who
/// hasn't had it, which counts once toward the day's limit, fills the subject
/// for its children without taking their day, and leaves an absent child to
/// have it another day.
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
        fixture.settings.dailyLimit = 2

        let result = UpNextEngine.plan(fixture.input)
        let picks = result.today.picks

        let card = try #require(picks.first { $0.isWholeClass })
        #expect(card.lessonID == "Intro-1")
        #expect(Set(card.children) == Set(names))
        #expect(picks.count == 2, "the whole-class card is one of the two")
        // Math is filled for everyone, so the other lesson is Geometry, for
        // children the card took: it took no one's day.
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

    @Test("The card waits while the class had the subject inside the window")
    func rotationSpacesTheClass() {
        var fixture = fixture()
        for child in names { fixture.give(child, "Fractions-1", on: -1) }

        let result = UpNextEngine.plan(fixture.input)

        #expect(!result.today.picks.contains { $0.isWholeClass })
    }

    @Test("In a subject set to Whole class (recorded, not planned), the switch plans nothing")
    func notPlannedInAWholeClassSubject() {
        var fixture = fixture()
        fixture.settings.modes[.math] = .wholeClass

        let result = UpNextEngine.plan(fixture.input)

        #expect(!result.today.picks.contains { $0.subject == .math })
    }

    @Test("A whole-class plan already on today's calendar takes no child's day")
    func plannedCardKeepsDaysFree() throws {
        var fixture = fixture()
        fixture.settings.dailyLimit = 2
        fixture.input.plans = [UpNextPlan(id: "plan", lessonID: "Intro-1", day: UpNextFixture.day(0), children: names)]

        let result = UpNextEngine.plan(fixture.input)

        let card = try #require(result.today.picks.first { $0.planID == "plan" })
        #expect(card.isWholeClass)
        #expect(result.today.picks.count == 2)
        #expect(result.today.picks.contains { $0.subject == .geometry })
    }
}
