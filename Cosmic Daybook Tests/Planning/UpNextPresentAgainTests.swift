import Foundation
import Testing
@testable import CosmicDaybook

/// Present again / Struggling (pass 2, 2026-12-11): a flagged lesson comes
/// back first in its subject for the child, until it is given to her again.
@Suite("Up next: present again")
struct UpNextPresentAgainTests {

    private func fixture() -> UpNextFixture {
        var fixture = UpNextFixture(children: ["Ava"])
        fixture.strand("Math", "Fractions", count: 3)
        fixture.current("Ava", .math, "Fractions")
        fixture.give("Ava", "Fractions-1", on: -3)
        return fixture
    }

    @Test("A flagged lesson she had comes back first, with a note saying why")
    func flaggedComesBack() throws {
        var fixture = fixture()
        fixture.input.presentAgain["Ava"] = [
            "Fractions-1": UpNextPresentAgain(since: UpNextFixture.day(-1), struggling: true)
        ]

        let result = UpNextEngine.plan(fixture.input)

        let pick = try #require(result.today.picks.first)
        #expect(pick.lessonID == "Fractions-1")
        #expect(pick.notes.contains("Ava gets it again: she was struggling with it."))
        // Once given again on the line, it isn't offered a second time.
        #expect(!result.preview.contains { $0.picks.contains { $0.lessonID == "Fractions-1" } })
    }

    @Test("Given again since the flag: the flag is answered")
    func answeredByAGiving() {
        var fixture = fixture()
        fixture.input.presentAgain["Ava"] = [
            "Fractions-1": UpNextPresentAgain(since: UpNextFixture.day(-5), struggling: false)
        ]

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.first?.lessonID == "Fractions-2")
    }

    @Test("A note on the lesson just given flags it the same day: it still comes back")
    func flaggedTheDayItWasGiven() throws {
        var fixture = fixture()
        fixture.give("Ava", "Fractions-1", on: -1)
        fixture.input.presentAgain["Ava"] = [
            "Fractions-1": UpNextPresentAgain(since: UpNextFixture.day(-1), struggling: true)
        ]

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.contains { $0.lessonID == "Fractions-1" && $0.children.contains("Ava") })
    }

    @Test("While a flag stands in a strand she doesn't move on in it")
    func flagHoldsTheStrand() {
        var fixture = fixture()
        fixture.input.presentAgain["Ava"] = [
            "Fractions-1": UpNextPresentAgain(since: UpNextFixture.day(-1), struggling: true)
        ]

        let result = UpNextEngine.plan(fixture.input)

        #expect(!result.today.picks.contains { $0.lessonID == "Fractions-2" && $0.children.contains("Ava") })
    }

    @Test("The ledger keeps one flag per child and lesson, and clears it")
    func ledgerRoundTrip() {
        let ledger = UpNextLedger.inMemory()
        let day = UpNextFixture.day(0)
        ledger.setPresentAgain(true, childID: "Ava", lessonID: "L1", on: day)
        ledger.setPresentAgain(true, childID: "Ava", lessonID: "L1", on: day, struggling: true)
        let flag = ledger.presentAgain()["Ava"]?["L1"]
        #expect(flag?.struggling == true)
        #expect(flag?.since == UpNextLedger.day(from: UpNextLedger.dayString(day)))
        ledger.setPresentAgain(false, childID: "Ava", lessonID: "L1", on: day)
        #expect(ledger.presentAgain().isEmpty)
    }
}
