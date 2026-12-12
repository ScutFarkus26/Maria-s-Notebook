import Foundation
import Testing
@testable import CosmicDaybook

/// How each subject is planned (docs/Plans/Plan - Up next lesson line.md ›
/// Subject modes): "In order" from strands, "When ready" from lessons
/// marked ready. "Whole class" was folded into In order on 2026-12-11.
@Suite("Up next subject modes")
struct UpNextModesTests {

    @Test("By default every subject is in order except Language, when ready")
    func defaults() {
        let settings = UpNextSettings.standard
        for subject in [UpNextSubject.math, .geometry, .biology, .geography, .history] {
            #expect(settings.mode(subject) == .inOrder)
        }
        #expect(settings.mode(.language) == .whenReady)
    }

    @Test("A saved Whole class mode reads as In order: the class is one big group")
    func savedWholeClassReadsInOrder() {
        var settings = UpNextSettings.standard
        settings.modes[.biology] = .wholeClass
        #expect(settings.mode(.biology) == .inOrder)
        #expect(!UpNextMode.choices.contains(.wholeClass))
    }

    @Test("A Biology lesson for the whole class is one big group: not split, and each child's lesson")
    func bigGroupNotSplit() {
        let names = (1...9).map { "C\($0)" }
        var fixture = UpNextFixture(children: names)
        fixture.strand("Biology", "Plants", count: 3)
        for child in names { fixture.current(child, .biology, "Plants") }

        let result = UpNextEngine.plan(fixture.input)

        let plants = result.today.picks.filter { $0.lessonID == "Plants-1" }
        #expect(plants.count == 1)
        #expect(plants.first?.children.count == 9)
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

    @Test("A lesson ready for her and her Math are both today, one each half")
    func whenReadyTakesTurns() {
        var fixture = UpNextFixture(children: ["Ava"])
        fixture.settings.modes[.language] = .whenReady
        fixture.strand("Math", "Fractions", count: 3)
        fixture.strand("Language", "Writing", count: 3)
        fixture.current("Ava", .math, "Fractions")
        fixture.give("Ava", "Fractions-1", on: -6)
        fixture.ready("Ava", "Writing-2")

        let result = UpNextEngine.plan(fixture.input)

        #expect(Set(result.today.picks.map(\.lessonID)) == ["Fractions-2", "Writing-2"])
        #expect(Set(result.today.picks.map(\.half)).count == 2)
    }

    @Test("No wait for a ready lesson: Language two days ago, the ready one is today")
    func whenReadyKeepsTheWindow() {
        var fixture = UpNextFixture(children: ["Ava"])
        fixture.settings.modes[.language] = .whenReady
        fixture.strand("Language", "Writing", count: 3)
        fixture.give("Ava", "Writing-1", on: -2)
        fixture.ready("Ava", "Writing-3")

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.map(\.lessonID) == ["Writing-3"])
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
