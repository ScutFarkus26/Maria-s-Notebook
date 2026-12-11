import Foundation
import Testing
@testable import CosmicDaybook

/// Boundary tests for `TodaySectionVisibility`, the rule that decides which
/// Today sections render at all.
///
/// Nothing here depends on the wall clock, the school calendar, or Core Data.
@Suite("Today section visibility")
struct TodaySectionVisibilityTests {

    // MARK: - Count-gated sections

    @Test("Todos, calendar, observations and the retrospective need a row to show")
    func countGatedSectionsNeedARow() {
        #expect(TodaySectionVisibility.showsTodos(count: 0) == false)
        #expect(TodaySectionVisibility.showsTodos(count: 1))

        #expect(TodaySectionVisibility.showsCalendarEvents(count: 0) == false)
        #expect(TodaySectionVisibility.showsCalendarEvents(count: 1))

        #expect(TodaySectionVisibility.showsRecentNotes(count: 0) == false)
        #expect(TodaySectionVisibility.showsRecentNotes(count: 1))

        #expect(TodaySectionVisibility.showsDoneToday(total: 0) == false)
        #expect(TodaySectionVisibility.showsDoneToday(total: 1))
    }

    @Test("The Restock card shows only when something is needed")
    func restockCardNeedsANeed() {
        #expect(TodaySectionVisibility.showsRestock(officeRun: 0, toOrder: 0) == false)
        #expect(TodaySectionVisibility.showsRestock(officeRun: 1, toOrder: 0))
        #expect(TodaySectionVisibility.showsRestock(officeRun: 0, toOrder: 2))
    }

    // MARK: - Orderings

    @Test("Needs you and the lessons own the macOS left column")
    func agendaPlacement() {
        #expect(TodaySectionVisibility.phoneOrder.contains(.agenda))
        #expect(TodaySectionVisibility.macLeftColumnOrder == [.needsYou, .agenda])
        #expect(TodaySectionVisibility.macRightColumnOrder.contains(.agenda) == false)
        #expect(TodaySectionVisibility.macRightColumnOrder.contains(.needsYou) == false)
    }

    @Test("The phone leads with Needs you, This week's card and the lessons, then Also today")
    func phoneLeadsWithThePlan() {
        #expect(Array(TodaySectionVisibility.phoneOrder.prefix(3)) == [.needsYou, .thisWeek, .agenda])
        #expect(
            Array(TodaySectionVisibility.phoneOrder.dropFirst(3))
                == TodayAlsoToday.allCases.flatMap(\.sections)
        )
    }

    @Test("Also today's three lines, in order, and what each opens")
    func alsoTodayLines() {
        #expect(TodayAlsoToday.allCases == [.whosNext, .meetingsAndWork, .todosAndRest])
        #expect(TodayAlsoToday.whosNext.sections == [.nextUp, .restOfWeek, .readyForNext, .followingPresentations])
        // Booked meetings have no time of day, so they live here with Due for a meeting.
        #expect(TodayAlsoToday.meetingsAndWork.sections == [.meetings, .goneQuiet, .schedule])
        #expect(
            TodayAlsoToday.todosAndRest.sections
                == [.todos, .dayCards, .watching, .recentNotes, .calendarEvents, .doneToday]
        )
    }

    @Test("A line hides only when every section is known to be empty")
    func alsoTodaySummary() {
        #expect(TodayAlsoToday.summary(counts: [0, 0, 0]) == .hidden)
        #expect(TodayAlsoToday.summary(counts: [2, 0, 3]) == .shown(count: 5))
        // A section that fetches its own rows keeps the line, with what is known counted.
        #expect(TodayAlsoToday.summary(counts: [0, nil]) == .shown(count: nil))
        #expect(TodayAlsoToday.summary(counts: [4, nil]) == .shown(count: 4))
    }

    @Test("Open lines round-trip through the stored list, unknown names ignored")
    func alsoTodayOpenLines() {
        let stored = TodayAlsoToday.storing([.todosAndRest, .whosNext])
        #expect(stored == "whosNext,todosAndRest")
        #expect(TodayAlsoToday.openLines(from: stored) == [.whosNext, .todosAndRest])
        #expect(TodayAlsoToday.openLines(from: "whosNext,someRetiredLine") == [.whosNext])
        #expect(TodayAlsoToday.openLines(from: "").isEmpty)
    }

    @Test("The Schedule section shows only when the timetable has something on the day, and school is open")
    func scheduleNeedsARowOnASchoolDay() {
        #expect(TodaySectionVisibility.showsSchedule(rowCount: 0, isNonSchoolDay: false) == false)
        #expect(TodaySectionVisibility.showsSchedule(rowCount: 3, isNonSchoolDay: false))
        // A holiday Monday: the Monday blocks don’t happen.
        #expect(TodaySectionVisibility.showsSchedule(rowCount: 3, isNonSchoolDay: true) == false)
        #expect(TodaySectionVisibility.showsSchedule(rowCount: 0, isNonSchoolDay: true) == false)
    }

    @Test("Gone quiet shows only when some open work has gone quiet")
    func goneQuietNeedsQuietWork() {
        #expect(TodaySectionVisibility.showsGoneQuiet(count: 0) == false)
        #expect(TodaySectionVisibility.showsGoneQuiet(count: 1))
    }

    @Test("The Meetings section shows only on a day with a scheduled meeting")
    func meetingsNeedAMeeting() {
        #expect(TodaySectionVisibility.showsMeetings(count: 0) == false)
        #expect(TodaySectionVisibility.showsMeetings(count: 1))
        // The "Due for a meeting" line alone keeps the section.
        #expect(TodaySectionVisibility.showsMeetings(count: 0, dueCount: 2))
    }

    @Test("The macOS right column is This week, then Also today")
    func macRightColumnMirrorsThePhone() {
        #expect(
            TodaySectionVisibility.macRightColumnOrder
                == [.thisWeek] + TodayAlsoToday.allCases.flatMap(\.sections)
        )
    }

    @Test("The Mac places every section, each in one column")
    func macPlacesEverySectionOnce() {
        let left = Set(TodaySectionVisibility.macLeftColumnOrder)
        let right = Set(TodaySectionVisibility.macRightColumnOrder)
        #expect(left.isDisjoint(with: right))
        #expect(left.union(right) == Set(TodaySection.allCases))
    }

    @Test("No ordering repeats a section")
    func orderingsAreDuplicateFree() {
        #expect(Set(TodaySectionVisibility.phoneOrder).count == TodaySectionVisibility.phoneOrder.count)
        #expect(
            Set(TodaySectionVisibility.macLeftColumnOrder).count
                == TodaySectionVisibility.macLeftColumnOrder.count
        )
        #expect(
            Set(TodaySectionVisibility.macRightColumnOrder).count
                == TodaySectionVisibility.macRightColumnOrder.count
        )
    }

    @Test("Every section the enum knows about is placed on the phone")
    func everySectionIsPlaced() {
        let placed = Set(TodaySectionVisibility.phoneOrder)
        #expect(placed == Set(TodaySection.allCases))
    }
}
