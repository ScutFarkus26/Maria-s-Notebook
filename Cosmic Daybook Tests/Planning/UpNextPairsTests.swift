import Foundation
import Testing
@testable import CosmicDaybook

/// Keep together / keep apart (pass 2, 2026-12-11), and Danny's swaps.
@Suite("Up next: keep together, keep apart")
struct UpNextPairsTests {

    private func fixture(_ names: [String]) -> UpNextFixture {
        var fixture = UpNextFixture(children: names)
        fixture.strand("Math", "Fractions", count: 3)
        for child in names { fixture.current(child, .math, "Fractions") }
        return fixture
    }

    @Test("Two kept apart are never in one group: the second waits for the lesson")
    func apartInOneGroup() throws {
        var fixture = fixture(["Ava", "Bea", "Cai"])
        fixture.input.pairs = [UpNextPair(.apart, "Ava", "Bea")]

        let result = UpNextEngine.plan(fixture.input)

        let pick = try #require(result.today.picks.first { $0.lessonID == "Fractions-1" })
        #expect(!(pick.children.contains("Ava") && pick.children.contains("Bea")))
    }

    @Test("A split lesson puts two kept apart in different groups and two kept together in one")
    func splitHonorsPairs() {
        let names = ["Ava", "Bea", "Cai", "Dov", "Eli", "Fay"]
        var fixture = fixture(names)
        fixture.settings.largestGroup = 3
        fixture.input.pairs = [UpNextPair(.apart, "Ava", "Bea"), UpNextPair(.together, "Ava", "Fay")]

        let result = UpNextEngine.plan(fixture.input)

        let groups = result.today.picks.filter { $0.lessonID == "Fractions-1" }.map { Set($0.children) }
        #expect(groups.count == 2)
        #expect(!groups.contains { $0.isSuperset(of: ["Ava", "Bea"]) })
        #expect(groups.contains { $0.isSuperset(of: ["Ava", "Fay"]) })
    }

    @Test("The ledger keeps one pair per two children, either way round")
    func ledgerPairs() {
        let ledger = UpNextLedger.inMemory()
        ledger.setPair(UpNextPair(.together, "Bea", "Ava"), on: true)
        ledger.setPair(UpNextPair(.apart, "Ava", "Bea"), on: true)
        #expect(ledger.pairs == [UpNextPair(.apart, "Ava", "Bea")])
        ledger.setPair(UpNextPair(.apart, "Bea", "Ava"), on: false)
        #expect(ledger.pairs.isEmpty)
    }

    @Test("Swaps: a child added or taken off by hand is noted once; absent children are not")
    func swaps() {
        let ledger = UpNextLedger.inMemory()
        let day = UpNextFixture.day(0)
        ledger.recordWrittenGroups(["P1": ["A", "B", "C"]], on: day)

        let noted = ledger.recordSwaps(now: ["P1": ["A", "D"]], ignoring: ["C"], on: day)

        #expect(Set(noted.map { "\($0.added ? "+" : "-")\($0.childID)" }) == ["+D", "-B"])
        #expect(ledger.recordSwaps(now: ["P1": ["A", "D"]], ignoring: ["C"], on: day).isEmpty)
        #expect(ledger.swaps.count == 2)
    }
}

@Suite("Up next: big groups go first")
struct UpNextBigGroupFirstTests {

    @Test("A Geography lesson most of the class is due for is one group the same day")
    func geographyTogether() throws {
        let names = ["Ava", "Bea", "Cai", "Dov", "Eli", "Fay"]
        var fixture = UpNextFixture(children: names)
        fixture.strand("Math", "Fractions", count: 3)
        fixture.strand("Geography", "Maps", count: 3)
        for child in names {
            fixture.current(child, .math, "Fractions")
            fixture.current(child, .geography, "Maps")
        }

        let result = UpNextEngine.plan(fixture.input)

        let maps = result.today.picks.filter { $0.lessonID == "Maps-1" }
        #expect(maps.count == 1)
        #expect(Set(maps.first?.children ?? []) == Set(names))
    }

    @Test("Geography given yesterday doesn't jump ahead of Math that has waited longer")
    func notEveryDay() {
        let names = ["Ava", "Bea", "Cai", "Dov"]
        var fixture = UpNextFixture(children: names)
        fixture.strand("Math", "Fractions", count: 4)
        fixture.strand("Geography", "Maps", count: 4)
        for child in names {
            fixture.current(child, .math, "Fractions")
            fixture.current(child, .geography, "Maps")
            fixture.give(child, "Fractions-1", on: -10)
            fixture.give(child, "Maps-1", on: -1)
        }

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.first?.lessonID == "Fractions-2")
        #expect(!result.today.picks.contains { $0.lessonID == "Maps-2" && !$0.isSecond })
    }
}
