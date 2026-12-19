import Foundation
import Testing
@testable import CosmicDaybook

// Work › Board's rules (2026-12-18): which column each piece of work sits in,
// the seven-day edge of Just given, the Monday edge of Done this week, the
// date line and its orange, the count, the moves, and the kind and search
// filters. December 2026: Monday the 14th, Thursday the 17th.
@Suite("Work Board Rules")
struct WorkBoardRulesTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        return calendar
    }

    private let locale = Locale(identifier: "en_US_POSIX")

    private func at(_ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0, second: Int = 0) throws -> Date {
        try #require(calendar.date(from: DateComponents(
            year: 2026, month: month, day: day, hour: hour, minute: minute, second: second
        )))
    }

    private func column(
        _ status: WorkStatus, givenOn: Date? = nil, hasCheckIn: Bool = false, completedAt: Date? = nil, now: Date
    ) -> WorkBoardRules.Column? {
        WorkBoardRules.column(
            for: .init(status: status, givenOn: givenOn, hasCheckIn: hasCheckIn, completedAt: completedAt),
            now: now, calendar: calendar
        )
    }

    // MARK: - Columns

    @Test("Working, given three days ago and not checked yet, is Just given")
    func activeAndNewIsJustGiven() throws {
        let now = try at(12, 17)
        #expect(column(.active, givenOn: try at(12, 14, 9), now: now) == .justGiven)
    }

    @Test("A done check-in moves new work to Working on it; a scheduled one doesn't count")
    func checkedNewWorkIsWorkingOnIt() throws {
        let now = try at(12, 17)
        #expect(column(.active, givenOn: try at(12, 16), hasCheckIn: true, now: now) == .workingOnIt)
    }

    @Test("Older working work and undated working work are Working on it")
    func olderWorkIsWorkingOnIt() throws {
        let now = try at(12, 17)
        #expect(column(.active, givenOn: try at(12, 1), now: now) == .workingOnIt)
        #expect(column(.active, givenOn: nil, now: now) == .workingOnIt)
    }

    @Test("Needs Review is Needs a check, however new and unchecked")
    func reviewIsNeedsACheck() throws {
        let now = try at(12, 17)
        #expect(column(.review, givenOn: try at(12, 17, 9), now: now) == .needsACheck)
        #expect(column(.review, givenOn: try at(10, 2), hasCheckIn: true, now: now) == .needsACheck)
    }

    @Test("Every closing status closed this week is Done this week")
    func closedThisWeekIsDone() throws {
        let now = try at(12, 17)
        for status in WorkStatus.closedCases {
            #expect(column(status, givenOn: try at(12, 1), completedAt: try at(12, 15, 0), now: now) == .doneThisWeek)
        }
    }

    @Test("Closed work with no closing day, or closed before Monday, isn't on the board")
    func olderClosedWorkIsOffTheBoard() throws {
        let now = try at(12, 17)
        #expect(column(.done, completedAt: nil, now: now) == nil)
        #expect(column(.mastered, completedAt: try at(12, 11), now: now) == nil)
    }

    // MARK: - The seven-day edge

    @Test("Just given starts at the start of the day six days before today")
    func sevenDayEdge() throws {
        let now = try at(12, 17, 15)
        // Today and the six days before: Friday the 11th through Thursday the 17th.
        #expect(WorkBoardRules.justGivenStart(now: now, calendar: calendar) == (try at(12, 11, 0)))
        #expect(column(.active, givenOn: try at(12, 11, 0), now: now) == .justGiven)
        #expect(column(.active, givenOn: try at(12, 11, 23, 59), now: now) == .justGiven)
        #expect(column(.active, givenOn: try at(12, 10, 23, 59, second: 59), now: now) == .workingOnIt)
        // Seven days ago to the hour is out: it is calendar days, not hours.
        #expect(column(.active, givenOn: try at(12, 10, 16), now: now) == .workingOnIt)
        // Work dated ahead (given for tomorrow) is just given too.
        #expect(column(.active, givenOn: try at(12, 18), now: now) == .justGiven)
    }

    // MARK: - The Monday edge

    @Test("This week starts on Monday, whatever day it is")
    func weekStartsOnMonday() throws {
        let monday = try at(12, 14, 0)
        for day in 14...20 {
            #expect(WorkBoardRules.weekStart(now: try at(12, day, 10), calendar: calendar) == monday)
        }
        #expect(WorkBoardRules.weekStart(now: try at(12, 21, 0), calendar: calendar) == (try at(12, 21, 0)))
        #expect(WorkBoardRules.weekStart(now: try at(12, 13, 23, 59), calendar: calendar) == (try at(12, 7, 0)))
    }

    @Test("Work closed on Monday counts for the week; the moment before doesn't")
    func mondayEdge() throws {
        let now = try at(12, 17)
        // WorkLogService stamps the start of the day it logged.
        #expect(column(.done, completedAt: try at(12, 14, 0), now: now) == .doneThisWeek)
        #expect(column(.done, completedAt: try at(12, 13, 23, 59, second: 59), now: now) == nil)
    }

    @Test("Sunday still shows the week's done work; Monday starts a new week")
    func weekendKeepsTheWeek() throws {
        let friday = try at(12, 18, 0)
        #expect(column(.done, completedAt: friday, now: try at(12, 20, 18)) == .doneThisWeek)
        #expect(column(.done, completedAt: friday, now: try at(12, 21, 0)) == nil)
    }

    // MARK: - The date line

    @Test("Past due and old work are orange; new work isn't")
    func lateWork() throws {
        let now = try at(12, 17)
        #expect(WorkBoardRules.isLate(dueAt: try at(12, 16), givenOn: try at(12, 10), now: now, calendar: calendar))
        // Due today isn't late yet.
        #expect(!WorkBoardRules.isLate(dueAt: try at(12, 17, 8), givenOn: try at(12, 10), now: now, calendar: calendar))
        // Given before November 1: old, the Work page's rule.
        #expect(WorkBoardRules.isLate(dueAt: nil, givenOn: try at(10, 8), now: now, calendar: calendar))
        #expect(!WorkBoardRules.isLate(dueAt: nil, givenOn: try at(11, 1, 9), now: now, calendar: calendar))
    }

    @Test("The date line names the day and colors it")
    func dateLines() throws {
        let now = try at(12, 17)
        func line(_ column: WorkBoardRules.Column, _ dates: WorkBoardRules.Dates) -> WorkBoardRules.DateLine? {
            WorkBoardRules.dateLine(column: column, dates: dates, now: now, calendar: calendar, locale: locale)
        }
        #expect(line(.justGiven, .init(givenOn: try at(12, 11))) == .init(text: "Given Fri", tone: .plain))
        #expect(line(.workingOnIt, .init(givenOn: try at(10, 8))) == .init(text: "Since Oct 8", tone: .late))
        #expect(line(.workingOnIt, .init(givenOn: try at(12, 1), dueAt: try at(12, 15))) == .init(
            text: "Due Tue", tone: .late
        ))
        #expect(line(.needsACheck, .init(givenOn: try at(12, 1), dueAt: try at(12, 21), isBookClub: true)) == .init(
            text: "Meets Mon", tone: .plain
        ))
        #expect(line(.doneThisWeek, .init(givenOn: try at(10, 1), completedAt: try at(12, 14, 0))) == .init(
            text: "Dec 14", tone: .done
        ))
        #expect(line(.workingOnIt, .init()) == nil)
    }

    // MARK: - Counts and moves

    @Test("Counts read parts, stages and steps")
    func counts() {
        #expect(WorkBoardRules.countLine(.parts(done: 4, of: 6)) == "4/6 children")
        #expect(WorkBoardRules.countLine(.stages(at: 2, of: 5)) == "2/5 stages")
        #expect(WorkBoardRules.countLine(.steps(done: 3, of: 4)) == "3/4 steps")
        #expect(WorkBoardRules.countLine(.parts(done: 0, of: 1)) == nil)
        #expect(WorkBoardRules.countLine(.steps(done: 0, of: 0)) == nil)
        #expect(WorkBoardRules.countLine(nil) == nil)
    }

    @Test("A card's menu offers the other columns with a status")
    func moves() {
        #expect(WorkBoardRules.moves(from: .justGiven) == [.needsACheck, .doneThisWeek])
        #expect(WorkBoardRules.moves(from: .workingOnIt) == [.needsACheck, .doneThisWeek])
        #expect(WorkBoardRules.moves(from: .needsACheck) == [.workingOnIt, .doneThisWeek])
        #expect(WorkBoardRules.moves(from: .doneThisWeek) == [.workingOnIt, .needsACheck])
        #expect(WorkBoardRules.Column.doneThisWeek.status == ChildrenWorkRules.Action.done.status)
        #expect(WorkBoardRules.moveToast(to: .doneThisWeek, count: 1) == "Marked done")
        #expect(WorkBoardRules.moveToast(to: .needsACheck, count: 1) == "Moved to Needs a check")
        #expect(WorkBoardRules.moveToast(to: .workingOnIt, count: 3) == "Moved 3 items to Working on it")
    }

    // MARK: - Filtering

    @Test("The kind chips filter the board")
    func kindChips() {
        func shows(_ kind: WorkKind?, under filter: ChildrenWorkRules.Filter) -> Bool {
            WorkBoardRules.matches(kind: kind, filter: filter, searchText: "", searchable: ["Long division"])
        }
        #expect(shows(.practiceLesson, under: .all))
        #expect(shows(.practiceLesson, under: .practice))
        #expect(shows(nil, under: .practice))
        #expect(!shows(.practiceLesson, under: .followUp))
        #expect(shows(.bookClub, under: .bookClub))
        #expect(!shows(.report, under: .projects))
        #expect(shows(.research, under: .projects))
    }

    @Test("The search matches the title, the lesson or a child, and nothing else")
    func search() {
        let searchable = ["Practice on paper", "Long Division", "Practice", "Avigail G, Toba F"]
        func shows(_ text: String) -> Bool {
            WorkBoardRules.matches(kind: .practiceLesson, filter: .all, searchText: text, searchable: searchable)
        }
        #expect(shows("  "))
        #expect(shows("paper"))
        #expect(shows("division"))
        #expect(shows("toba"))
        #expect(!shows("Elisheva"))
        // The chip still applies under a search.
        #expect(!WorkBoardRules.matches(
            kind: .practiceLesson, filter: .reports, searchText: "toba", searchable: searchable
        ))
    }
}
