import Foundation
import Testing
@testable import CosmicDaybook

/// Covers the Up next engine's day-to-day rules: missing children, what has
/// already happened today, halves, strands and the preview.
@Suite("Up next engine: the day")
struct UpNextEngineDayTests {

    // MARK: - Missing children

    @Test("A group missing half its children waits up to two school days")
    func bigShareMissingMovesTheGroup() {
        var fixture = UpNextFixture(children: ["Ava", "Bea"])
        fixture.strand("Math", "Fractions", count: 3)
        fixture.current("Ava", .math, "Fractions")
        fixture.current("Bea", .math, "Fractions")
        fixture.input.absent[UpNextFixture.day(0)] = ["Bea"]

        let moved = UpNextEngine.plan(fixture.input)
        let key = UpNextEngine.groupKey(lessonID: "Fractions-1", children: ["Ava", "Bea"])
        #expect(moved.today.postponed == [key])
        #expect(moved.today.picks.isEmpty)

        fixture.input.postponed[key] = [UpNextFixture.day(-1)]
        #expect(UpNextEngine.plan(fixture.input).today.picks.isEmpty, "still waiting the second day")
        fixture.input.postponed[key] = [UpNextFixture.day(-2), UpNextFixture.day(-1)]
        let goesAhead = UpNextEngine.plan(fixture.input)
        #expect(goesAhead.today.picks.first?.children == ["Ava"])
    }

    @Test("One of four missing: the lesson goes ahead, and with no group coming she is flagged one-on-one")
    func smallShareMissingGoesAhead() {
        let names = ["Ava", "Bea", "Cai", "Dov"]
        var fixture = UpNextFixture(children: names)
        fixture.strand("Math", "Fractions", count: 3)
        for child in names { fixture.current(child, .math, "Fractions") }
        fixture.input.absent[UpNextFixture.day(0)] = ["Dov"]

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.first?.children == ["Ava", "Bea", "Cai"])
        #expect(result.flags.contains(UpNextFlag(kind: .oneOnOne, childID: "Dov", lessonID: "Fractions-1")))
    }

    @Test("Not today skips her without counting as not ready")
    func notToday() {
        var fixture = UpNextFixture(children: ["Ava", "Bea", "Cai"])
        fixture.strand("Math", "Fractions", count: 3)
        for child in ["Ava", "Bea", "Cai"] { fixture.current(child, .math, "Fractions") }
        fixture.input.notToday = ["Cai"]

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.first?.children == ["Ava", "Bea"])
        // She isn't missing from the group (no one-on-one), nor marked Not ready.
        #expect(result.flags.isEmpty)
        #expect(result.today.postponed.isEmpty)
    }

    // MARK: - After the morning

    @Test("A lesson given today keeps her slot: nothing else is added for her")
    func givenToday() {
        var fixture = UpNextFixture(children: ["Ava", "Bea"])
        fixture.strand("Math", "Fractions", count: 3)
        fixture.strand("Geometry", "Lines", count: 3)
        fixture.current("Ava", .math, "Fractions")
        fixture.current("Ava", .geometry, "Lines")
        fixture.current("Bea", .geometry, "Lines")
        fixture.give("Ava", "Fractions-1", on: 0)

        let result = UpNextEngine.plan(fixture.input)

        let hers = result.today.picks.filter { $0.children.contains("Ava") }
        #expect(hers.count == 1)
        #expect(hers.first?.isGiven == true)
        #expect(hers.first?.children == ["Ava"])
        #expect(result.grid["Ava"]?[.math] == .given(UpNextFixture.day(0)))
    }

    @Test("An unrecorded earlier plan holds her subject until Danny answers")
    func unrecordedPlanWaits() {
        var fixture = UpNextFixture(children: ["Ava"])
        fixture.strand("Math", "Fractions", count: 3)
        fixture.current("Ava", .math, "Fractions")
        fixture.input.unrecordedPlans = [
            UpNextPlan(id: "old", lessonID: "Fractions-1", day: UpNextFixture.day(-2), children: ["Ava"])
        ]

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.isEmpty)
        #expect(result.grid["Ava"]?[.math] == .notRecorded(UpNextFixture.day(-2)))
    }

    @Test("Not ready today takes her off the lesson; marked before, she is first in line for it")
    func notReady() {
        var fixture = UpNextFixture(children: ["Ava", "Bea", "Cai", "Dov"])
        fixture.strand("Math", "Fractions", count: 3)
        fixture.strand("Geometry", "Lines", count: 3)
        fixture.current("Ava", .math, "Fractions")
        for child in ["Bea", "Cai", "Dov"] { fixture.current(child, .geometry, "Lines") }

        fixture.input.notReady["Ava"] = ["Fractions-1": [UpNextFixture.day(0)]]
        let today = UpNextEngine.plan(fixture.input)
        #expect(!today.today.picks.contains { $0.children.contains("Ava") })

        fixture.input.notReady["Ava"] = ["Fractions-1": [UpNextFixture.day(-1)]]
        let tomorrow = UpNextEngine.plan(fixture.input)
        #expect(tomorrow.today.picks.first?.children == ["Ava"])
    }

    @Test("Not ready twice on one lesson raises a question")
    func notReadyTwiceFlags() {
        var fixture = UpNextFixture(children: ["Ava"])
        fixture.strand("Math", "Fractions", count: 3)
        fixture.current("Ava", .math, "Fractions")
        fixture.input.notReady["Ava"] = ["Fractions-1": [UpNextFixture.day(-3), UpNextFixture.day(-1)]]

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.flags == [UpNextFlag(kind: .notReadyAgain, childID: "Ava", lessonID: "Fractions-1")])
    }

    @Test("Once today is written, a redraw keeps the same picks and adds none")
    func stableAfterTheMorningWrite() {
        let names = ["Ava", "Bea", "Cai", "Dov", "Eli", "Fay", "Gil", "Hal"]
        var fixture = UpNextFixture(children: names)
        for (offset, child) in names.enumerated() {
            fixture.strand("Math", "S\(offset % 3)", count: 3)
            fixture.current(child, .math, "S\(offset % 3)")
        }
        let morning = UpNextEngine.plan(fixture.input)

        fixture.input.plans = morning.today.picks.enumerated().map { offset, pick in
            UpNextPlan(
                id: "w\(offset)", lessonID: pick.lessonID, day: UpNextFixture.day(0), children: pick.children,
                half: pick.half, isTarget: false
            )
        }
        fixture.input.todayWritten = true
        // Someone drops off a card after the write: the slot is not refilled.
        fixture.input.notToday = ["Ava"]
        let redraw = UpNextEngine.plan(fixture.input)

        #expect(Set(redraw.today.picks.map(\.id)) == Set(morning.today.picks.map(\.id)))
        #expect(redraw.today.picks.allSatisfy { $0.planID != nil })
    }

    // MARK: - Halves, strands, preview

    @Test("A child with a co-teacher in the morning has her lesson in the afternoon")
    func awayHalf() {
        var fixture = UpNextFixture(children: ["Ava"])
        fixture.strand("Math", "Fractions", count: 3)
        fixture.current("Ava", .math, "Fractions")
        fixture.input.away[UpNextFixture.day(0)] = [.morning: ["Ava"]]

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.first?.half == .afternoon)
    }

    @Test("No strand, or a finished one, means Pick strand; the app never picks")
    func noStrand() {
        var fixture = UpNextFixture(children: ["Ava", "Bea"])
        fixture.strand("Math", "Fractions", count: 2)
        fixture.current("Bea", .math, "Fractions")
        fixture.give("Bea", "Fractions-1", on: -20)
        fixture.give("Bea", "Fractions-2", on: -19)

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.isEmpty)
        #expect(result.noStrand[.math] == ["Ava", "Bea"])
        #expect(result.grid["Ava"]?[.math] == .pickStrand)
        #expect(result.grid["Bea"]?[.math] == .pickStrand)
    }

    @Test("Two strands kept in one subject: either can supply the lesson, never both")
    func twoStrandsInOneSubject() {
        var fixture = UpNextFixture(children: ["Ava", "Bea"])
        fixture.strand("Math", "Fractions", count: 3)
        fixture.strand("Math", "Decimals", count: 3)
        fixture.current("Ava", .math, "Fractions")
        fixture.current("Ava", .math, "Decimals")
        fixture.current("Bea", .math, "Decimals")

        let result = UpNextEngine.plan(fixture.input)

        // Decimals-1 covers both children, so it wins.
        #expect(result.today.picks.map(\.lessonID) == ["Decimals-1"])
        #expect(result.today.picks.first?.children == ["Ava", "Bea"])
    }

    @Test("The preview follows on from today and shows in the grid")
    func previewFollowsToday() {
        var fixture = UpNextFixture(children: ["Ava"])
        fixture.strand("Math", "Fractions", count: 3)
        fixture.strand("Language", "Verbs", count: 3)
        fixture.current("Ava", .math, "Fractions")
        fixture.current("Ava", .language, "Verbs")
        fixture.give("Ava", "Verbs-1", on: -30)
        fixture.give("Ava", "Fractions-1", on: -20)

        let result = UpNextEngine.plan(fixture.input)

        // No wait between lessons: both today (Math in the morning), the next two tomorrow.
        #expect(Set(result.today.picks.map(\.lessonID)) == ["Verbs-2", "Fractions-2"])
        #expect(Set(result.preview.first?.picks.map(\.lessonID) ?? []) == ["Verbs-3", "Fractions-3"])
        #expect(result.grid["Ava"]?[.language] == .today)
        #expect(result.grid["Ava"]?[.math] == .today)
    }
}
