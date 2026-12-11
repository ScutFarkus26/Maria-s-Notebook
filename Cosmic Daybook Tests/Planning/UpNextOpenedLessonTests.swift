import Foundation
import Testing
@testable import CosmicDaybook

/// A click or tap on an Up next lesson (2026-12-11): what it opens, taken
/// from the row, and a sheet that stays the same while the list's times move.
@Suite("Up next: opening a lesson from its row")
@MainActor
struct UpNextOpenedLessonTests {
    private static let ava = "6E1C4F0A-0000-4000-8000-000000000001"
    private static let math = "6E1C4F0A-0000-4000-8000-0000000000A1"
    private static let plan = "6E1C4F0A-0000-4000-8000-0000000000B1"

    private static func row(
        lesson: String = math, plan: String? = plan, day: Int? = 0, start: Int = 555
    ) -> UpNextRunningRow {
        let token = UpNextToken(planID: plan, lessonID: lesson, children: [ava])
        return UpNextRunningRow(
            token: token, lessonID: lesson, lessonName: "Bead frame", children: token.children,
            childNames: "Ava A", planID: token.planID, isPinned: false, length: 30,
            timed: UpNextTimedItem(id: token.text, dayIndex: day, start: start, end: start + 30)
        )
    }

    private static func dayName(_ index: Int) -> String { index == 0 ? "Today" : "Monday" }

    @Test("Today's planned lesson opens with its plan, its time and Start")
    func todaysPlannedLesson() throws {
        let opened = try #require(UpNextOpenedLesson(row: Self.row(), dayName: Self.dayName))
        #expect(opened.lessonID == UUID(uuidString: Self.math))
        #expect(opened.planID == UUID(uuidString: Self.plan))
        #expect(opened.isToday)
        #expect(opened.when == "Today ~9:15")
        #expect(opened.childNames == "Ava A")
    }

    @Test("A lesson on a later day says which day, and isn't today's")
    func laterDay() throws {
        let opened = try #require(UpNextOpenedLesson(row: Self.row(day: 1, start: 585), dayName: Self.dayName))
        #expect(!opened.isToday)
        #expect(opened.when == "Monday ~9:45")
    }

    @Test("A lesson Up next only previews opens with no plan")
    func previewHasNoPlan() throws {
        let opened = try #require(UpNextOpenedLesson(row: Self.row(plan: nil), dayName: Self.dayName))
        #expect(opened.planID == nil)
        #expect(opened.id == Self.math)
    }

    @Test("A lesson that doesn't fit in the days ahead has no time")
    func noDay() throws {
        let opened = try #require(UpNextOpenedLesson(row: Self.row(day: nil), dayName: Self.dayName))
        #expect(opened.when == nil)
        #expect(!opened.isToday)
    }

    @Test("The same lesson a minute later is the same sheet")
    func stableAcrossTimes() throws {
        let first = try #require(UpNextOpenedLesson(row: Self.row(start: 555), dayName: Self.dayName))
        let later = try #require(UpNextOpenedLesson(row: Self.row(start: 560), dayName: Self.dayName))
        #expect(first.id == later.id)
        #expect(first.id == Self.plan)
    }

    @Test("A row whose lesson id isn't one opens nothing")
    func badLessonID() {
        #expect(UpNextOpenedLesson(row: Self.row(lesson: "not-an-id"), dayName: Self.dayName) == nil)
    }
}
