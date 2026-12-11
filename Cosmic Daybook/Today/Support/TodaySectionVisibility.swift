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
    case agenda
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

    /// iPhone and iPad, top to bottom: the day's plan first — the lessons,
    /// led by the Next card, then its meetings, the day's schedule, and the
    /// work gone quiet — then
    /// the Needs-a-lesson card and her todo list, then what she is watching
    /// (ready-for-next, following presentations, observations), then the
    /// external feeds, and last the retrospective.
    ///
    /// There is no Right Now hero any more, on either platform: its Next up
    /// is the Next card at the top of the plan, and its "open work to check"
    /// count is Gone quiet's header plus the todo list's due check-ins.
    ///
    /// There is no Overdue section: it duplicated the Todos section's own
    /// "Overdue" subgroup with a single row that only navigated away, and
    /// was removed (bug hunt 2026-10-12).
    ///
    /// The Up next trial sits above it all, on both platforms, for as long as
    /// it runs beside the week calendar (2026-11-28); it hides itself on any
    /// day but today and on a day without school.
    static let phoneOrder: [TodaySection] = [
        .needsYou,
        .thisWeek,
        .agenda,
        .meetings,
        .schedule,
        .goneQuiet,
        .dayCards,
        .todos,
        .watching,
        .readyForNext,
        .followingPresentations,
        .recentNotes,
        .calendarEvents,
        .doneToday
    ]

    /// macOS left column, the wide one: the day's plan, full height — the
    /// lessons, then the meetings, the schedules, then the work gone quiet.
    static let macLeftColumnOrder: [TodaySection] = [.needsYou, .agenda, .meetings, .schedule, .goneQuiet]

    /// macOS right column, 340 pt: the phone ordering minus the plan.
    static let macRightColumnOrder: [TodaySection] = phoneOrder.filter {
        !macLeftColumnOrder.contains($0)
    }
}
