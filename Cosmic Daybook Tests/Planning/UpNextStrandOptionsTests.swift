import Foundation
import Testing
@testable import CosmicDaybook

/// Pick a strand's list (`UpNextInput.strandOptions`): finished strands are
/// left out, and a strand whose first lesson's prerequisite she hasn't had is
/// listed last as needing it first.
@Suite("Up next strand options")
struct UpNextStrandOptionsTests {

    @Test("A strand she has finished is not offered; one she is partway through is")
    func finishedStrandsHidden() {
        var fixture = UpNextFixture(children: ["Ava"])
        fixture.strand("Math", "Fractions", count: 2)
        fixture.strand("Math", "Decimals", count: 2)
        fixture.give("Ava", "Fractions-1", on: -3)
        fixture.give("Ava", "Fractions-2", on: -2)
        fixture.give("Ava", "Decimals-1", on: -1)

        let options = fixture.input.strandOptions(child: "Ava", subject: .math)

        #expect(options.map(\.strand.sequence) == ["Decimals"])
        #expect(options.allSatisfy { $0.isAvailable })
    }

    @Test("Another child who hasn't finished it still sees it")
    func finishedIsPerChild() {
        var fixture = UpNextFixture(children: ["Ava", "Bea"])
        fixture.strand("Math", "Fractions", count: 1)
        fixture.give("Ava", "Fractions-1", on: -1)

        #expect(fixture.input.strandOptions(child: "Ava", subject: .math).isEmpty)
        #expect(fixture.input.strandOptions(child: "Bea", subject: .math).map(\.strand.sequence) == ["Fractions"])
    }

    @Test("A strand whose first lesson needs a lesson she hasn't had is greyed, last, naming that strand")
    func prerequisiteStrandNeeded() {
        var fixture = UpNextFixture(children: ["Ava"])
        fixture.strand("Math", "Algebra", count: 2)
        fixture.strand("Math", "Fractions", count: 2)
        fixture.strand("Math", "Ratio", count: 2)
        fixture.input.prerequisites["Algebra-1"] = ["Fractions-2"]

        let options = fixture.input.strandOptions(child: "Ava", subject: .math)

        #expect(options.map(\.strand.sequence) == ["Fractions", "Ratio", "Algebra"])
        let algebra = options.last
        #expect(algebra?.isAvailable == false)
        #expect(algebra?.needsLine == "Needs Fractions first")
    }

    @Test("Once she has had the prerequisite, the strand is open again")
    func prerequisiteMet() {
        var fixture = UpNextFixture(children: ["Ava"])
        fixture.strand("Math", "Algebra", count: 2)
        fixture.strand("Math", "Fractions", count: 2)
        fixture.input.prerequisites["Algebra-1"] = ["Fractions-2"]
        fixture.give("Ava", "Fractions-2", on: -1)

        let options = fixture.input.strandOptions(child: "Ava", subject: .math)

        #expect(options.first { $0.strand.sequence == "Algebra" }?.isAvailable == true)
    }

    @Test("A strand she has already started needs nothing first, and a prerequisite in its own strand doesn't count")
    func startedOrSameStrandNeedsNothing() {
        var fixture = UpNextFixture(children: ["Ava"])
        fixture.strand("Math", "Algebra", count: 3)
        fixture.strand("Math", "Fractions", count: 2)
        fixture.strand("Geometry", "Lines", count: 2)
        fixture.input.prerequisites["Algebra-1"] = ["Fractions-2"]
        fixture.input.prerequisites["Lines-1"] = ["Lines-2"]
        fixture.give("Ava", "Algebra-2", on: -1)

        let math = fixture.input.strandOptions(child: "Ava", subject: .math)
        let geometry = fixture.input.strandOptions(child: "Ava", subject: .geometry)

        #expect(math.allSatisfy { $0.isAvailable })
        #expect(geometry.allSatisfy { $0.isAvailable })
    }
}
