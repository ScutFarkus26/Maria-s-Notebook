import Foundation
import Testing
@testable import CosmicDaybook

/// The Everyone row's follow-up line (Danny, 2026-12-14): typed once, it
/// fills every child's follow-up line; a child's line changed by hand keeps
/// her own words, and a child given Follow-up later picks it up.
@Suite("Given sheet: one follow-up for everyone")
@MainActor
struct GivenEveryoneFollowUpTests {

    private let children = ["A", "B", "C", "D"].map {
        UpNextRecordChild(id: $0, name: "Child \($0)", checkFirst: nil, isAbsent: $0 == "D")
    }

    @Test("Typed under Everyone, it fills each child with Follow-up")
    func fillsEveryone() {
        var answers = GivenAnswers(children)
        answers.setEveryoneFollowUp(true, children)
        answers.setEveryoneFollowUpTitle("Make a chart of multiples of 3", children)
        #expect(answers.followUpTitles["A"] == "Make a chart of multiples of 3")
        #expect(answers.followUpTitles["C"] == "Make a chart of multiples of 3")
        #expect(answers.followUpTitles["D"] == nil, "away, so no follow-up")
    }

    @Test("A child's own line stays when the Everyone line changes")
    func ownLineStays() {
        var answers = GivenAnswers(children)
        answers.setEveryoneFollowUp(true, children)
        answers.setEveryoneFollowUpTitle("Multiples of 3", children)
        answers.followUpTitles["B"] = "Multiples of 2"
        answers.setEveryoneFollowUpTitle("Multiples of 3 to 30", children)
        #expect(answers.followUpTitles["A"] == "Multiples of 3 to 30")
        #expect(answers.followUpTitles["B"] == "Multiples of 2")
    }

    @Test("A child given Follow-up afterwards gets the Everyone line")
    func laterChild() {
        var answers = GivenAnswers(children)
        answers.setFollowUp(true, for: "A")
        answers.setEveryoneFollowUpTitle("Multiples of 3", children)
        answers.setFollowUp(true, for: "C")
        #expect(answers.followUpTitles["C"] == "Multiples of 3")
        #expect(answers.followUpTitles["B"] == nil)
    }
}
