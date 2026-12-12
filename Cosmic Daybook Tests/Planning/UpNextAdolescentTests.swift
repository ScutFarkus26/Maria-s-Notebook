import Foundation
import Testing
@testable import CosmicDaybook

/// The adolescents on the line (Danny, 2026-12-11): Math and Geometry only,
/// picked only on a day with his turn in the adolescent room, grouped by
/// next lesson like everyone else and mixed with upper children on it.
@Suite("Up next adolescents")
struct UpNextAdolescentTests {

    private static let adolescents: Set<String> = ["Sarah Z", "Sarah M", "Tiffy", "Baila"]

    /// Four adolescents and Ava (upper elementary). The Sarahs and Tiffy are
    /// on Fractions-2, Baila on Fractions-4; all four on Lines-1 in Geometry
    /// and Words-1 in Language. Turn days: today and day 2.
    private func fixture(turnDays: [Int] = [0, 2]) -> UpNextFixture {
        var fixture = UpNextFixture(children: ["Ava", "Baila", "Sarah M", "Sarah Z", "Tiffy"])
        fixture.input.children = fixture.input.children.map {
            UpNextChild(id: $0.id, name: $0.name, isAdolescent: Self.adolescents.contains($0.id))
        }
        fixture.input.adolescentTurnDays = Set(turnDays.map(UpNextFixture.day))
        fixture.strand("Math", "Fractions", count: 8)
        fixture.strand("Geometry", "Lines", count: 6)
        fixture.strand("Language", "Words", count: 6)
        for child in Self.adolescents {
            fixture.current(child, .math, "Fractions")
            fixture.current(child, .geometry, "Lines")
            fixture.current(child, .language, "Words")
            fixture.give(child, "Fractions-1", on: -20)
        }
        for lesson in ["Fractions-2", "Fractions-3"] { fixture.give("Baila", lesson, on: -20) }
        return fixture
    }

    private func picks(_ day: UpNextDay, for child: String) -> [UpNextPick] {
        day.picks.filter { $0.children.contains(child) }
    }

    @Test("Adolescents get Math or Geometry on a turn day, the other on the next, and nothing between")
    func turnDaysAlternate() throws {
        let result = UpNextEngine.plan(fixture().input)
        let today = picks(result.today, for: "Sarah Z")
        let between = picks(try #require(result.preview.first), for: "Sarah Z")
        let next = picks(result.preview[1], for: "Sarah Z")
        #expect(today.count == 1)
        #expect(between.isEmpty)
        #expect(next.count == 1)
        #expect(Set((today + next).map(\.subject)) == [.math, .geometry])
        let all = ([result.today] + result.preview).flatMap(\.picks)
        #expect(!all.contains { $0.subject == .language && !$0.children.allSatisfy { $0 == "Ava" } })
    }

    @Test("Children on the same next lesson are one group; the one ahead has her own")
    func groupsByNextLesson() {
        var fixture = fixture()
        // Geometry given yesterday, so today is Math for all four.
        for child in Self.adolescents { fixture.give(child, "Lines-1", on: -1) }
        let result = UpNextEngine.plan(fixture.input)
        let fractions = result.today.picks.first { $0.lessonID == "Fractions-2" }
        #expect(Set(fractions?.children ?? []) == ["Sarah M", "Sarah Z", "Tiffy"])
        #expect(result.today.picks.first { $0.lessonID == "Fractions-4" }?.children == ["Baila"])
    }

    @Test("An upper child on the same lesson joins the adolescents' group")
    func mixesWithUpper() {
        var fixture = fixture()
        for child in Self.adolescents { fixture.give(child, "Lines-1", on: -1) }
        fixture.current("Ava", .math, "Fractions")
        fixture.give("Ava", "Fractions-1", on: -20)
        let result = UpNextEngine.plan(fixture.input)
        let fractions = result.today.picks.first { $0.lessonID == "Fractions-2" }
        #expect(Set(fractions?.children ?? []) == ["Ava", "Sarah M", "Sarah Z", "Tiffy"])
    }

    @Test("With no turn today, no adolescent is picked or left first in line")
    func noTurnNoLessons() {
        let result = UpNextEngine.plan(fixture(turnDays: [1]).input)
        #expect(!result.today.picks.contains { !$0.children.allSatisfy { $0 == "Ava" } })
        #expect(result.today.firstInLineNext.allSatisfy { $0 == "Ava" })
        #expect(result.preview[0].picks.contains { $0.children.contains("Sarah Z") })
    }

    @Test("No one is held for a group across the levels")
    func noHoldsAcrossLevels() {
        var fixture = fixture()
        for child in Self.adolescents { fixture.give(child, "Lines-1", on: -1) }
        // Ava is one lesson ahead of the Sarahs and alone on Fractions-3:
        // the Sarahs behind her don't hold her.
        fixture.current("Ava", .math, "Fractions")
        for lesson in ["Fractions-1", "Fractions-2"] { fixture.give("Ava", lesson, on: -20) }
        // Baila alone on Fractions-4 isn't held for Ava, one behind her.
        let result = UpNextEngine.plan(fixture.input)
        #expect(result.today.picks.contains { $0.lessonID == "Fractions-3" && $0.children == ["Ava"] })
        #expect(result.today.picks.contains { $0.lessonID == "Fractions-4" && $0.children == ["Baila"] })
        #expect(result.today.held.isEmpty)
    }

    @Test("The week grid shows an adolescent's other subjects as not planned")
    func gridNotPlanned() {
        let result = UpNextEngine.plan(fixture().input)
        #expect(result.grid["Sarah Z"]?[.language] == .notPlanned)
        #expect(result.grid["Sarah Z"]?[.biology] == .notPlanned)
        #expect(result.grid["Ava"]?[.language] != .notPlanned)
        #expect(result.noStrand[.language]?.contains("Sarah Z") != true)
    }
}
