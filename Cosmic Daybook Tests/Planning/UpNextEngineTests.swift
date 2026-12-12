import Foundation
import Testing
@testable import CosmicDaybook

/// Covers the Up next engine's rules (docs/Plans/Plan - Up next lesson line.md
/// › Rules): no wait between lessons, a first then a second lesson a day,
/// picking lessons rather than children, group sizes, holds, the daily limit,
/// targets, missing children, and staying put once today is on the calendar.
@Suite("Up next engine")
struct UpNextEngineTests {

    // MARK: - Rotation

    @Test("No wait in a strand: the lesson after yesterday's is offered today")
    func noWaitInAStrand() {
        var fixture = UpNextFixture(children: ["Ava", "Bea"])
        fixture.strand("Math", "Fractions", count: 5)
        fixture.current("Ava", .math, "Fractions")
        fixture.current("Bea", .math, "Fractions")
        fixture.give("Ava", "Fractions-1", on: -1)
        fixture.give("Bea", "Fractions-1", on: -1)
        fixture.give("Ava", "Fractions-2", on: -1)

        let result = UpNextEngine.plan(fixture.input)

        #expect(Set(result.today.picks.map(\.lessonID)) == ["Fractions-2", "Fractions-3"])
        #expect(result.preview.first?.picks.contains { $0.children.contains("Ava") } == true)
        #expect(result.grid["Ava"]?[.math] == .given(UpNextFixture.day(-1)))
    }

    @Test("Her first lesson is the subject she has gone longest without; a second comes after, in the other half")
    func secondLessonInOtherHalf() {
        var fixture = UpNextFixture(children: ["Ava"])
        fixture.strand("Math", "Fractions", count: 3)
        fixture.strand("Geometry", "Lines", count: 3)
        fixture.current("Ava", .math, "Fractions")
        fixture.current("Ava", .geometry, "Lines")
        fixture.give("Ava", "Fractions-1", on: -10)
        fixture.give("Ava", "Lines-1", on: -20)

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.map(\.lessonID) == ["Lines-2", "Fractions-2"])
        #expect(Set(result.today.picks.map(\.half)).count == 2)
    }

    @Test("Seconds wait until every child has a first")
    func secondsAfterFirsts() {
        var fixture = UpNextFixture(children: ["Ava", "Bea"])
        fixture.strand("Math", "Fractions", count: 3)
        fixture.strand("Geometry", "Lines", count: 3)
        fixture.current("Ava", .math, "Fractions")
        fixture.current("Ava", .geometry, "Lines")
        fixture.current("Bea", .math, "Fractions")
        fixture.give("Ava", "Lines-1", on: -1)
        fixture.give("Bea", "Fractions-1", on: -2)

        let result = UpNextEngine.plan(fixture.input)

        // One first each, then Ava's second, last on the list.
        #expect(result.today.picks.count == 3)
        #expect(result.today.picks.last?.children == ["Ava"])
        #expect(result.today.picks.last?.isSecond == true)
        #expect(result.today.picks.filter(\.isSecond).count == 1)
    }

    @Test("Every lesson marked ready is in line, one a day, in name order")
    func readyLessonsInOrder() {
        var fixture = UpNextFixture(children: ["Ava"])
        fixture.strand("Language", "Words", count: 3)
        fixture.settings.modes[.language] = .whenReady
        fixture.ready("Ava", "Words-3", "Words-1", "Words-2")

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.map(\.lessonID) == ["Words-1"])
        #expect(result.preview.prefix(2).flatMap(\.picks).map(\.lessonID) == ["Words-2", "Words-3"])
    }

    @Test("A strand whose next lesson is planned for a later day waits for it")
    func waitsForAPlannedLesson() {
        var fixture = UpNextFixture(children: ["Ava"])
        fixture.strand("Math", "Fractions", count: 4)
        fixture.current("Ava", .math, "Fractions")
        fixture.input.plans = [
            UpNextPlan(id: "p1", lessonID: "Fractions-1", day: UpNextFixture.day(2), children: ["Ava"])
        ]

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.isEmpty)
        #expect(result.preview.first?.picks.isEmpty == true)
    }

    @Test("Lessons, not children: the lesson covering the most children goes first")
    func lessonsNotChildren() {
        var fixture = UpNextFixture(children: ["Ava", "Bea", "Cai", "Dov"])
        fixture.strand("Math", "Fractions", count: 3)
        fixture.strand("Geometry", "Lines", count: 3)
        for child in ["Ava", "Bea", "Cai"] { fixture.current(child, .math, "Fractions") }
        fixture.current("Dov", .geometry, "Lines")

        let result = UpNextEngine.plan(fixture.input)

        // No count limit: Dov has his lesson too, after the bigger group.
        #expect(result.today.picks.map(\.lessonID) == ["Fractions-1", "Lines-1"])
        #expect(result.today.picks.first?.children == ["Ava", "Bea", "Cai"])
        #expect(result.today.firstInLineNext.isEmpty)
    }

    @Test("A child who waited yesterday goes before a bigger group the next day")
    func waitersGoFirst() {
        var fixture = UpNextFixture(children: ["Ava", "Bea", "Cai", "Dov"])
        fixture.strand("Math", "Fractions", count: 3)
        fixture.strand("Geometry", "Lines", count: 3)
        for child in ["Ava", "Bea", "Cai"] { fixture.current(child, .math, "Fractions") }
        fixture.current("Dov", .geometry, "Lines")
        // The three had a lesson yesterday; Dov hasn't had one for a while.
        for child in ["Ava", "Bea", "Cai"] { fixture.give(child, "Lines-1", on: -1) }

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.first?.children == ["Dov"])
    }

    // MARK: - Groups

    @Test("More ready than the largest group split into even groups the same day")
    func largestGroup() {
        let names = ["Ava", "Bea", "Cai", "Dov", "Eli", "Fay", "Gil"]
        var fixture = UpNextFixture(children: names)
        fixture.strand("Math", "Fractions", count: 3)
        for child in names { fixture.current(child, .math, "Fractions") }

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.map(\.children.count) == [4, 3])
        #expect(result.today.firstInLineNext.isEmpty)
    }

    @Test("A strand switched to Whole class for now gives its next lesson to everyone at once")
    func wholeClassForNowStrand() {
        let names = ["Ava", "Bea", "Cai", "Dov", "Eli", "Fay", "Gil"]
        var fixture = UpNextFixture(children: names)
        fixture.strand("Geography", "Chapter 2", count: 3, wholeClass: true)
        for child in names { fixture.current(child, .geography, "Chapter 2") }

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.first?.children.count == 7, "more than the largest group")
        #expect(result.today.picks.first?.isWholeClass == true)
    }

    @Test("A lone child with someone a step behind is held, at most two school days")
    func holdForGroup() {
        var fixture = UpNextFixture(children: ["Ava", "Bea"])
        fixture.strand("Geometry", "Angles", count: 4)
        fixture.current("Ava", .geometry, "Angles")
        fixture.current("Bea", .geometry, "Angles")
        // Ava has another strand to go on with while Angles waits for Bea.
        fixture.strand("Math", "Fractions", count: 3)
        fixture.current("Ava", .math, "Fractions")
        fixture.give("Ava", "Fractions-1", on: -3)
        fixture.give("Ava", "Angles-1", on: -3)
        fixture.give("Ava", "Angles-2", on: -2)
        fixture.give("Bea", "Angles-1", on: -3)

        let held = UpNextEngine.plan(fixture.input)
        #expect(held.today.held == [UpNextEngine.holdKey(childID: "Ava", lessonID: "Angles-3")])
        #expect(!held.today.picks.contains { $0.lessonID == "Angles-3" })
        #expect(held.today.picks.contains { $0.lessonID == "Fractions-2" && $0.children == ["Ava"] })
        // Bea, a step behind, has hers today.
        #expect(held.today.picks.contains { $0.lessonID == "Angles-2" && $0.children == ["Bea"] })

        fixture.input.heldSince[UpNextEngine.holdKey(childID: "Ava", lessonID: "Angles-3")] = UpNextFixture.day(-2)
        let released = UpNextEngine.plan(fixture.input)
        #expect(released.today.picks.contains { $0.lessonID == "Angles-3" && $0.children == ["Ava"] })
    }

    @Test("A card suggests holding for a child one step behind, and changes nothing")
    func oneStepBehindSuggestion() {
        var fixture = UpNextFixture(children: ["Ava", "Bea", "Cai"])
        fixture.strand("Geometry", "Angles", count: 4)
        for child in ["Ava", "Bea", "Cai"] { fixture.current(child, .geometry, "Angles") }
        for child in ["Ava", "Bea"] { fixture.give(child, "Angles-1", on: -10) }

        let result = UpNextEngine.plan(fixture.input)

        let pick = result.today.picks.first { $0.lessonID == "Angles-2" }
        #expect(pick?.children == ["Ava", "Bea"])
        #expect(pick?.notes.first?.contains("Cai is one step behind in Angles") == true)
    }

    // MARK: - No count limit

    @Test("No count limit: every due child gets a lesson, whatever Danny's other lessons that day")
    func noCountLimit() {
        let names = ["Ava", "Bea", "Cai", "Dov", "Eli", "Fay", "Gil", "Hal"]
        var fixture = UpNextFixture(children: names)
        for (offset, child) in names.enumerated() {
            fixture.strand("Math", "S\(offset)", count: 2)
            fixture.current(child, .math, "S\(offset)")
        }
        fixture.input.otherLessons[UpNextFixture.day(0)] = 2

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.count == 8)
        #expect(result.today.firstInLineNext.isEmpty)
    }

    // MARK: - Targets

    @Test("A target goes first, covers its subject and the week plans around it")
    func targets() {
        var fixture = UpNextFixture(children: ["Ava", "Bea"])
        fixture.strand("Geography", "Chapter 2", count: 3)
        fixture.strand("History", "Group 1", count: 3)
        fixture.current("Ava", .geography, "Chapter 2")
        fixture.current("Bea", .geography, "Chapter 2")
        fixture.input.plans = [
            UpNextPlan(id: "p1", lessonID: "Group 1-1", day: UpNextFixture.day(0), children: ["Ava"]),
            UpNextPlan(id: "p2", lessonID: "Group 1-2", day: UpNextFixture.day(2), children: ["Bea"])
        ]

        let result = UpNextEngine.plan(fixture.input)

        let target = result.today.picks.first { $0.planID == "p1" }
        #expect(target?.isTarget == true)
        #expect(target?.subject == .history)
        // Bea's own strand isn't held up by her History target in two days.
        #expect(result.today.picks.contains { $0.children.contains("Bea") && $0.lessonID == "Chapter 2-1" })
        #expect(result.grid["Ava"]?[.history] == .today)
    }

    @Test("History is its own subject: an old Counts as Biology is no longer read")
    func historyIsItsOwnSubject() {
        var fixture = UpNextFixture(children: ["Ava"])
        fixture.strand("History", "Group 1", count: 3)
        fixture.strand("Biology", "Botany", count: 3)
        fixture.current("Ava", .biology, "Botany")
        var plan = UpNextPlan(id: "p1", lessonID: "Group 1-1", day: UpNextFixture.day(0), children: ["Ava"])
        plan.countsAs = .biology
        fixture.input.plans = [plan]

        let result = UpNextEngine.plan(fixture.input)

        #expect(result.today.picks.first { $0.planID == "p1" }?.subject == .history)
        // Her Botany is a lesson of its own today, in the other half.
        #expect(result.today.picks.contains { $0.lessonID == "Botany-1" })
    }
}
