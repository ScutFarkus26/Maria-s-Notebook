import Foundation
import Testing
@testable import CosmicDaybook

/// How each subject is planned (docs/Plans/Plan - Up next lesson line.md ›
/// Subject modes): "In order" from strands, "Whole class" left out of the
/// rotation and the limit, "When ready" from lessons marked ready.
@Suite("Up next subject modes")
struct UpNextModesTests {

    @Test("By default Math and Geometry are in order, Language when ready, Biology and Geography whole class")
    func defaults() {
        let settings = UpNextSettings.standard
        #expect(settings.mode(.math) == .inOrder)
        #expect(settings.mode(.geometry) == .inOrder)
        #expect(settings.mode(.language) == .whenReady)
        #expect(settings.mode(.biology) == .wholeClass)
        #expect(settings.mode(.geography) == .wholeClass)
    }

    @Test("A whole-class lesson on the calendar takes no place in the day and no child's turn")
    func wholeClassNotCounted() {
        var fixture = UpNextFixture(children: ["Ava", "Bea"])
        fixture.settings.modes[.biology] = .wholeClass
        fixture.settings.dailyLimit = 1
        fixture.strand("Biology", "Plants", count: 3)
        fixture.strand("Math", "Fractions", count: 3)
        fixture.current("Ava", .math, "Fractions")
        fixture.current("Bea", .math, "Fractions")
        fixture.input.plans = [UpNextPlan(
            id: "bio", lessonID: "Plants-1", day: UpNextFixture.day(0), children: ["Ava", "Bea"]
        )]

        let result = UpNextEngine.plan(fixture.input)

        #expect(Set(result.today.picks.map(\.lessonID)) == ["Plants-1", "Fractions-1"])
        let math = result.today.picks.first { $0.lessonID == "Fractions-1" }
        #expect(math?.children.sorted() == ["Ava", "Bea"])
        #expect(result.noStrand[.biology] == nil)
        #expect(result.grid["Ava"]?[.biology] == .wholeClass)
    }

    @Test("Up next never picks a whole-class lesson itself")
    func wholeClassNeverPicked() {
        var fixture = UpNextFixture(children: ["Ava"])
        fixture.settings.modes[.geography] = .wholeClass
        fixture.strand("Geography", "Maps", count: 3)
        fixture.current("Ava", .geography, "Maps")

        let result = UpNextEngine.plan(fixture.input)

        #expect(([result.today] + result.preview).allSatisfy { $0.picks.isEmpty })
    }

    @Test("When ready: children ready for the same lesson are grouped; nothing ready, nothing asked")
    func whenReadyGroups() {
        var fixture = UpNextFixture(children: ["Ava", "Bea", "Cai"])
        fixture.settings.modes[.language] = .whenReady
        fixture.strand("Language", "Writing", count: 4)
        fixture.ready("Ava", "Writing-3")
        fixture.ready("Bea", "Writing-3")

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.map(\.lessonID) == ["Writing-3"])
        #expect(result.today.picks.first?.children.sorted() == ["Ava", "Bea"])
        #expect(result.noStrand[.language] == nil)
        #expect(result.grid["Cai"]?[.language] == .nothingReady)
    }

    @Test("A lesson ready for her takes its turn with Math: one lesson a day, the other tomorrow")
    func whenReadyTakesTurns() {
        var fixture = UpNextFixture(children: ["Ava"])
        fixture.settings.modes[.language] = .whenReady
        fixture.strand("Math", "Fractions", count: 3)
        fixture.strand("Language", "Writing", count: 3)
        fixture.current("Ava", .math, "Fractions")
        fixture.give("Ava", "Fractions-1", on: -6)
        fixture.ready("Ava", "Writing-2")

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.count == 1)
        let both = Set([result.today.picks.first?.lessonID, result.preview.first?.picks.first?.lessonID])
        #expect(both == ["Fractions-2", "Writing-2"])
    }

    @Test("The rotation holds for a ready lesson: had Language this week, it waits")
    func whenReadyKeepsTheWindow() {
        var fixture = UpNextFixture(children: ["Ava"])
        fixture.settings.modes[.language] = .whenReady
        fixture.strand("Language", "Writing", count: 3)
        fixture.give("Ava", "Writing-1", on: -2)
        fixture.ready("Ava", "Writing-3")

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.isEmpty)
        #expect(result.grid["Ava"]?[.language] == .given(UpNextFixture.day(-2)))
    }

    @Test("A ready lesson she has had, or one already planned for her, isn't offered again")
    func whenReadySkipsHadAndPlanned() {
        var fixture = UpNextFixture(children: ["Ava", "Bea"])
        fixture.settings.modes[.language] = .whenReady
        fixture.strand("Language", "Writing", count: 3)
        fixture.give("Ava", "Writing-2", on: -20)
        fixture.ready("Ava", "Writing-2")
        fixture.ready("Bea", "Writing-3")
        fixture.input.plans = [UpNextPlan(
            id: "p", lessonID: "Writing-3", day: UpNextFixture.day(2), children: ["Bea"]
        )]

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.isEmpty)
    }
}
