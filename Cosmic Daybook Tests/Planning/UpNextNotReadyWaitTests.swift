import Foundation
import Testing
@testable import CosmicDaybook

/// Not ready makes the group wait (pass 2, 2026-12-11): on a child's first
/// two not-ready days the whole lesson waits a day with her; after that the
/// others go ahead. Next time it comes up, its card asks to check she's ready.
@Suite("Up next: not ready, the group waits")
struct UpNextNotReadyWaitTests {

    private func fixture() -> UpNextFixture {
        var fixture = UpNextFixture(children: ["Ava", "Bea", "Cai"])
        fixture.strand("Math", "Fractions", count: 3)
        for child in ["Ava", "Bea", "Cai"] { fixture.current(child, .math, "Fractions") }
        return fixture
    }

    @Test("Marked not ready today for the first time: nobody has the lesson today")
    func groupWaitsToday() {
        var fixture = fixture()
        fixture.input.notReady["Ava"] = ["Fractions-1": [UpNextFixture.day(0)]]

        let result = UpNextEngine.plan(fixture.input)

        #expect(!result.today.picks.contains { $0.lessonID == "Fractions-1" })
        let next = result.preview.first?.picks.first { $0.lessonID == "Fractions-1" }
        #expect(Set(next?.children ?? []) == ["Ava", "Bea", "Cai"])
    }

    @Test("A second not-ready day still holds the group")
    func secondDayStillWaits() {
        var fixture = fixture()
        fixture.input.notReady["Ava"] = ["Fractions-1": [UpNextFixture.day(-2), UpNextFixture.day(0)]]

        let result = UpNextEngine.plan(fixture.input)

        #expect(!result.today.picks.contains { $0.lessonID == "Fractions-1" })
    }

    @Test("On her third not-ready day the others go ahead without her")
    func thirdDayOthersGoAhead() {
        var fixture = fixture()
        fixture.input.notReady["Ava"] = [
            "Fractions-1": [UpNextFixture.day(-4), UpNextFixture.day(-2), UpNextFixture.day(0)]
        ]

        let result = UpNextEngine.plan(fixture.input)

        let pick = result.today.picks.first { $0.lessonID == "Fractions-1" }
        #expect(Set(pick?.children ?? []) == ["Bea", "Cai"])
    }

    @Test("Not ready before: the lesson's card says to check she's ready")
    func readyCheckNote() throws {
        var fixture = fixture()
        fixture.input.notReady["Ava"] = ["Fractions-1": [UpNextFixture.day(-1)]]

        let result = UpNextEngine.plan(fixture.input)

        let pick = try #require(result.today.picks.first { $0.lessonID == "Fractions-1" })
        let name = try #require(fixture.input.lessons["Fractions-1"]?.name)
        #expect(pick.notes.contains("Check Ava is ready for \(name)."))
        #expect(!pick.notes.contains { $0.contains("Bea") })
    }

    @Test("The line after Not ready says the group waits, or goes ahead")
    func takeOffLines() {
        #expect(UpNextTodayModel.takeOffLine(
            who: "Naomi", count: 1, lesson: "Long Division", notReady: true, groupWaits: true,
            everyone: 3, movedTo: "Monday", planStays: false
        ) == "Naomi isn't ready for Long Division. The group waits a day with her: moved to Monday.")
        #expect(UpNextTodayModel.takeOffLine(
            who: "Naomi", count: 1, lesson: "Long Division", notReady: true, groupWaits: false,
            everyone: 3, movedTo: nil, planStays: false
        ) == "Naomi isn't ready for Long Division. The others go ahead without her.")
        #expect(UpNextTodayModel.takeOffLine(
            who: "Naomi", count: 1, lesson: "Long Division", notReady: false, groupWaits: false,
            everyone: 3, movedTo: nil, planStays: true
        ) == "Naomi skips Long Division today. Your plan stays on the calendar.")
    }
}
