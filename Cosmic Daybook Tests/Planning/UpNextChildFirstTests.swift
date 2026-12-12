import Foundation
import Testing
@testable import CosmicDaybook

/// Up next's children-first order (Danny, 2026-12-11): the child who has
/// waited longest leads, takes her longest-waiting strand (a group winning
/// among strands that have waited about as long), and the others due for it
/// join, split into even groups.
@Suite("Up next: children first")
struct UpNextChildFirstTests {

    private func children(_ pick: UpNextPick?) -> Set<String> { Set(pick?.children ?? []) }

    @Test("The child who has gone longest without a lesson goes first")
    func longestWaitLeads() {
        var fixture = UpNextFixture(children: ["Ava", "Bea"])
        fixture.strand("Math", "Fractions", count: 3)
        fixture.strand("Geometry", "Lines", count: 3)
        fixture.current("Ava", .math, "Fractions")
        fixture.current("Bea", .geometry, "Lines")
        fixture.give("Ava", "Fractions-1", on: -1)
        fixture.give("Bea", "Lines-1", on: -6)

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.first?.children == ["Bea"])
        #expect(result.today.picks.count == 2)
    }

    @Test("Among strands that have waited about as long, the one with a group wins")
    func groupWinsATie() {
        var fixture = UpNextFixture(children: ["Ava", "Bea", "Cai"])
        fixture.strand("Math", "Fractions", count: 3)
        fixture.strand("Geometry", "Lines", count: 3)
        fixture.current("Ava", .math, "Fractions")
        for child in ["Ava", "Bea", "Cai"] { fixture.current(child, .geometry, "Lines") }
        fixture.give("Ava", "Fractions-1", on: -10)
        fixture.give("Ava", "Lines-1", on: -9)
        fixture.give("Bea", "Lines-1", on: -9)
        fixture.give("Cai", "Lines-1", on: -9)

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.first?.lessonID == "Lines-2")
        #expect(children(result.today.picks.first) == ["Ava", "Bea", "Cai"])
    }

    @Test("Five ready for one lesson stay one group rather than three in another")
    func readyFiveStayWhole() {
        let names = ["Ava", "Bea", "Cai", "Dov", "Eli"]
        var fixture = UpNextFixture(children: names)
        fixture.settings.modes[.language] = .whenReady
        fixture.strand("Math", "Fractions", count: 3)
        fixture.strand("Language", "Writing", count: 3)
        for child in names { fixture.ready(child, "Writing-2") }
        for child in ["Ava", "Bea", "Cai"] {
            fixture.current(child, .math, "Fractions")
            fixture.give(child, "Fractions-1", on: -5)
            fixture.give(child, "Writing-1", on: -6)
        }
        fixture.give("Dov", "Writing-1", on: -1)
        fixture.give("Eli", "Writing-1", on: -1)

        let result = UpNextEngine.plan(fixture.input)

        let first = result.today.picks.first { !$0.isSecond }
        #expect(first?.lessonID == "Writing-2")
        #expect(children(first) == Set(names))
    }

    @Test("Six on one lesson make two groups of three; seven make four and three")
    func evenGroups() {
        for (count, sizes) in [(6, [3, 3]), (7, [4, 3]), (10, [5, 5])] {
            let names = (1...count).map { "C\($0)" }
            var fixture = UpNextFixture(children: names)
            fixture.strand("Math", "Fractions", count: 3)
            for name in names { fixture.current(name, .math, "Fractions") }

            let result = UpNextEngine.plan(fixture.input)

            let groups = result.today.picks.filter { $0.lessonID == "Fractions-1" }
            #expect(groups.map(\.children.count) == sizes)
            #expect(Set(groups.flatMap(\.children)) == Set(names))
        }
    }

    @Test("Alone with a classmate a step behind, she has another strand while the lesson waits for them")
    func holdsForAClassmate() {
        var fixture = UpNextFixture(children: ["Ava", "Bea"])
        fixture.strand("Math", "Fractions", count: 5)
        fixture.strand("Geometry", "Lines", count: 3)
        fixture.current("Ava", .math, "Fractions")
        fixture.current("Ava", .geometry, "Lines")
        fixture.current("Bea", .math, "Fractions")
        fixture.give("Ava", "Fractions-1", on: -2)
        fixture.give("Ava", "Fractions-2", on: -2)
        fixture.give("Ava", "Lines-1", on: -3)
        fixture.give("Bea", "Fractions-1", on: -1)

        let result = UpNextEngine.plan(fixture.input)

        let ava = result.today.picks.first { $0.children.contains("Ava") }
        #expect(ava?.lessonID == "Lines-2")
        #expect(result.today.held.contains(UpNextEngine.holdKey(childID: "Ava", lessonID: "Fractions-3")))
    }

    @Test("A strand gone a week untouched isn't held: she has it alone")
    func weeklyCheckBeatsTheHold() {
        var fixture = UpNextFixture(children: ["Ava", "Bea"])
        fixture.strand("Math", "Fractions", count: 5)
        fixture.current("Ava", .math, "Fractions")
        fixture.current("Bea", .math, "Fractions")
        fixture.give("Ava", "Fractions-1", on: -12)
        fixture.give("Ava", "Fractions-2", on: -12)
        fixture.give("Bea", "Fractions-1", on: -1)

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.contains { $0.lessonID == "Fractions-3" && $0.children == ["Ava"] })
    }

    @Test("A child out tomorrow doesn't start a group lesson today")
    func outTomorrowDoesntJoin() {
        var fixture = UpNextFixture(children: ["Ava", "Bea", "Cai"])
        fixture.strand("Math", "Fractions", count: 3)
        for child in ["Ava", "Bea", "Cai"] { fixture.current(child, .math, "Fractions") }
        fixture.input.absent[UpNextFixture.day(1)] = ["Cai"]

        let result = UpNextEngine.plan(fixture.input)

        let group = result.today.picks.first { $0.lessonID == "Fractions-1" }
        #expect(children(group) == ["Ava", "Bea"])
    }

    @Test("Half the group absent: the lesson waits up to two school days for them")
    func waitsForAbsentChildren() {
        var fixture = UpNextFixture(children: ["Ava", "Bea"])
        fixture.strand("Math", "Fractions", count: 3)
        fixture.current("Ava", .math, "Fractions")
        fixture.current("Bea", .math, "Fractions")
        for day in 0...1 { fixture.input.absent[UpNextFixture.day(day)] = ["Bea"] }
        fixture.input.absent[UpNextFixture.day(2)] = ["Bea"]

        let result = UpNextEngine.plan(fixture.input)

        #expect(!result.today.picks.contains { $0.lessonID == "Fractions-1" })
        #expect(!(result.preview.first?.picks.contains { $0.lessonID == "Fractions-1" } ?? true))
        // The third day, still out: Ava has it without her.
        #expect(result.preview[1].picks.contains { $0.lessonID == "Fractions-1" && $0.children == ["Ava"] })
    }

    @Test("A lesson isn't offered until she has had its prerequisites")
    func prerequisites() {
        var fixture = UpNextFixture(children: ["Ava"])
        fixture.strand("Math", "Fractions", count: 3)
        fixture.strand("Geometry", "Lines", count: 3)
        fixture.current("Ava", .math, "Fractions")
        fixture.input.prerequisites["Fractions-1"] = ["Lines-1"]

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.isEmpty)
    }
}
