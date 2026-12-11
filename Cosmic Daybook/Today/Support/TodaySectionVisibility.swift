// TodaySectionVisibility.swift
// The single rule that decides which Today sections the guide sees.
//
// Today used to render every section it owns whether or not the section had
// anything in it: the reminders section (retired 2026-11-03) arrived each
// morning holding forty-one undated Apple Reminders from last year, the day
// pad (its card left Today 2026-11-22) announced itself while
// the pad was empty, the parent-report nudge (taken out 2026-11-21) stayed up
// for three weeks after the cycle closed. A screen that always looks the same tells the guide
// nothing, so she stopped reading it.
//
// The rule here is the opposite: a section earns its place on the screen by
// carrying something she could act on today. One section is deliberately
// exempt and always renders — the Agenda — because for it "nothing" is itself
// the answer she came for, and on macOS it is the wide left column that would
// otherwise be a void.
//
// Nothing here touches Core Data or reads the clock. Every function takes
// value inputs and, where a date matters, an explicit reference date, exactly
// as `LessonsAndWorkTriage` does — so every boundary below is testable.
// The section views convert their fetched rows to counts and ask here.

import Foundation

// MARK: - Sections

/// A section Today can render, in its own right. The raw values are stable
/// because they name the sections in test failures and log lines; nothing
/// persists them.
enum TodaySection: String, CaseIterable, Sendable {
    /// Needs you: every warning, one row and one button each (`TodayNeedsYou`).
    case needsYou
    /// The Jewish school add-on's This week card, when its part is on.
    case thisWeek
    /// The lessons, in two halves (`TodayDayHalves`).
    case agenda
    /// Next up: the undated plans, with Add to Today (Also today › Who's next).
    case nextUp
    /// Up next's rest of the week (Also today › Who's next).
    case restOfWeek
    case meetings
    case schedule
    case goneQuiet
    case dayCards
    case todos
    case watching
    case readyForNext
    case followingPresentations
    case recentNotes
    case calendarEvents
    case doneToday
}

// MARK: - Visibility

/// Whether each Today section has anything worth showing.
enum TodaySectionVisibility {

    // MARK: Count-gated sections

    /// The todo list shows only when the day has todos on it. Capture survives
    /// the section disappearing: "New Todo" lives in the toolbar `+` menu.
    static func showsTodos(count: Int) -> Bool { count > 0 }

    /// External calendar feed — nothing synced for the day means nothing to say.
    static func showsCalendarEvents(count: Int) -> Bool { count > 0 }

    /// Recent observations, the guide's own writing from the last day or two.
    static func showsRecentNotes(count: Int) -> Bool { count > 0 }

    /// The day's scheduled meetings and the "Due for a meeting" line, in a
    /// small section of their own after the lessons — gone when there are
    /// no bookings and nobody is due.
    static func showsMeetings(count: Int, dueCount: Int = 0) -> Bool { count > 0 || dueCount > 0 }

    /// The day on the Schedules timetable (the rooms, turns and people),
    /// after the meetings — only when it has something on the day, and
    /// never on a day school is closed.
    static func showsSchedule(rowCount: Int, isNonSchoolDay: Bool) -> Bool {
        rowCount > 0 && !isNonSchoolDay
    }

    /// Open work nobody has touched in a while, after the meetings — gone
    /// when every piece of open work has been seen recently.
    static func showsGoneQuiet(count: Int) -> Bool { count > 0 }

    /// The Restock day card: only when something is needed, on the office
    /// run or to order. An assistant marking a staple Out reaches the guide
    /// here and nowhere else (no notifications).
    static func showsRestock(officeRun: Int, toOrder: Int) -> Bool { officeRun > 0 || toOrder > 0 }

    /// The retrospective roll-up (lessons presented, work checked, meetings held).
    static func showsDoneToday(total: Int) -> Bool { total > 0 }

    // MARK: - Orderings

    /// iPhone and iPad, top to bottom (plan "Today in two halves"): Needs
    /// you, the Jewish school add-on's This week card, the lessons in two
    /// halves, then the three Also today lines and what each opens
    /// (`TodayAlsoToday`).
    ///
    /// Booked meetings carry no time of day (`MeetingScheduler` books the
    /// start of a day), so none sits in a half: they are under Meetings and
    /// work with Due for a meeting.
    static let phoneOrder: [TodaySection] = [.needsYou, .thisWeek, .agenda]
        + TodayAlsoToday.allCases.flatMap(\.sections)

    /// macOS left column, the wide one: Needs you and the two halves.
    static let macLeftColumnOrder: [TodaySection] = [.needsYou, .agenda]

    /// macOS right column, 340 pt: This week, then Also today, open by default.
    static let macRightColumnOrder: [TodaySection] = phoneOrder.filter {
        !macLeftColumnOrder.contains($0)
    }
}

// MARK: - Also today

/// The three lines at the foot of Today, each opening its sections in place.
enum TodayAlsoToday: String, CaseIterable, Sendable {
    case whosNext
    case meetingsAndWork
    case todosAndRest

    var title: String {
        switch self {
        case .whosNext: "Who's next"
        case .meetingsAndWork: "Meetings and work"
        case .todosAndRest: "Todos and the rest"
        }
    }

    /// What the line holds, in plain words, under its title.
    var subtitle: String {
        switch self {
        case .whosNext: "Next up, ready for a next lesson, following"
        case .meetingsAndWork: "Meetings, work gone quiet, schedule"
        case .todosAndRest: "Todos, restock, watching, notes, calendar, done"
        }
    }

    /// The sections the line opens, in order.
    var sections: [TodaySection] {
        switch self {
        case .whosNext: [.nextUp, .restOfWeek, .readyForNext, .followingPresentations]
        case .meetingsAndWork: [.meetings, .goneQuiet, .schedule]
        case .todosAndRest: [.todos, .dayCards, .watching, .recentNotes, .calendarEvents, .doneToday]
        }
    }

    /// What a line shows: hidden, or its count (nil when it can't be told).
    enum Summary: Equatable, Sendable {
        case hidden
        case shown(count: Int?)
    }

    /// The line's count from its sections' counts. A section that fetches its
    /// own rows (todos, watching, following) gives nil: the line can't know
    /// it is empty, so it stays, and counts only what it knows.
    static func summary(counts: [Int?]) -> Summary {
        let known = counts.compactMap(\.self).reduce(0, +)
        let hasUnknown = counts.contains(nil)
        if known == 0 && !hasUnknown { return .hidden }
        return .shown(count: known > 0 ? known : nil)
    }

    /// Which lines are open, from the stored list ("whosNext,todosAndRest").
    static func openLines(from stored: String) -> Set<TodayAlsoToday> {
        Set(stored.split(separator: ",").compactMap { TodayAlsoToday(rawValue: String($0)) })
    }

    /// The stored list after `line` is opened or closed.
    static func storing(_ open: Set<TodayAlsoToday>) -> String {
        allCases.filter(open.contains).map(\.rawValue).joined(separator: ",")
    }

    /// Open by default on the Mac, where the right column has the room;
    /// closed on iPhone and iPad.
    static var defaultStored: String {
        #if os(macOS)
        storing(Set(allCases))
        #else
        ""
        #endif
    }
}
