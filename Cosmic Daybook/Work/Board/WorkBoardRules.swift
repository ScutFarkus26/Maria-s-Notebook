// WorkBoardRules.swift
// The rules Work › Board goes by (2026-12-18): which of the four columns a
// piece of work sits in, the line of words under it (its date, orange when
// it's late), its count of parts, stages or steps, and what the kind chips
// and the search field leave on the board. Pure: plain values in, plain
// values out, so the board and the tests agree.
//
// The columns:
// - Just given: open work given in the last seven days with no check-in yet.
// - Working on it: the rest of the open work the child is working on.
// - Needs a check: open work marked Needs Review.
// - Done this week: work closed since Monday, crossed out. Older closed work
//   isn't on the board; it is in History.
//
// Old work is the Work page's rule (`ChildrenWorkRules.isOld`: given before
// November 1 of the school year in progress), so the board and the clear-out
// banner call the same items old.

import Foundation

nonisolated enum WorkBoardRules {

    // MARK: - Columns

    enum Column: String, CaseIterable, Identifiable, Sendable {
        case justGiven, workingOnIt, needsACheck, doneThisWeek

        var id: String { rawValue }

        var title: String {
            switch self {
            case .justGiven: "Just given"
            case .workingOnIt: "Working on it"
            case .needsACheck: "Needs a check"
            case .doneThisWeek: "Done this week"
            }
        }

        /// The status a card moved into this column takes. Just given has
        /// none: it is open work nobody has checked yet, which a move can't
        /// make true.
        var status: WorkStatus? {
            switch self {
            case .justGiven: nil
            case .workingOnIt: .active
            case .needsACheck: .review
            case .doneThisWeek: .done
            }
        }
    }

    /// The columns a card's menu offers to move it to: the other columns
    /// with a status of their own. Just given is Working already, so its
    /// cards aren't offered Working on it.
    static func moves(from column: Column) -> [Column] {
        let current = column.status ?? .active
        return Column.allCases.filter { $0.status != nil && $0.status != current }
    }

    /// The toast after a tick or a move: "Marked done" (the Done button's
    /// own words), "Moved to Needs a check", "Moved 3 items to Working on it".
    static func moveToast(to column: Column, count: Int) -> String {
        if column == .doneThisWeek { return ChildrenWorkRules.Action.done.toast(count: count) }
        return count == 1 ? "Moved to \(column.title)" : "Moved \(count) items to \(column.title)"
    }

    /// What decides a piece of work's column.
    struct Facts: Equatable, Sendable {
        var status: WorkStatus
        /// The day it was given (`ChildrenWorkRules.givenOn`).
        var givenOn: Date?
        /// Whether any check-in on it has been done. A scheduled check-in
        /// waiting for its day doesn't count: giving a lesson schedules one
        /// at once (`PracticeCheckInTiming`), so "has a check-in row" would
        /// leave Just given empty. A skipped one doesn't count either: the
        /// guide didn't look.
        var hasCheckIn: Bool
        /// When it was closed: `WorkLogService` stamps the start of the day
        /// it was logged.
        var completedAt: Date?
    }

    /// How many days count as "just given": today and the six days before
    /// it, by the classroom's calendar days, not by the hour.
    static let justGivenDays = 7

    /// The column `facts` put a piece of work in, or nil when it isn't on the
    /// board (closed before this week). The order decides, first match wins:
    ///
    /// 1. Closed: Done this week if it was closed on or after this week's
    ///    Monday, else off the board.
    /// 2. Needs Review: Needs a check, however new. The guide marked it to
    ///    look at, and that is what the column is for.
    /// 3. Working, given in the last seven days and not checked yet: Just
    ///    given. Work given three days ago with no check-in is Just given,
    ///    though its status is Working.
    /// 4. Any other open work: Working on it.
    static func column(for facts: Facts, now: Date, calendar: Calendar) -> Column? {
        if facts.status.isClosed {
            guard let completedAt = facts.completedAt else { return nil }
            return completedAt >= weekStart(now: now, calendar: calendar) ? .doneThisWeek : nil
        }
        if facts.status == .review { return .needsACheck }
        if !facts.hasCheckIn, let givenOn = facts.givenOn,
           givenOn >= justGivenStart(now: now, calendar: calendar) {
            return .justGiven
        }
        return .workingOnIt
    }

    /// The first moment that counts as "just given": the start of the day
    /// six days before today. Work given on it or later (a date still ahead
    /// too) is Just given; work given the day before isn't.
    static func justGivenStart(now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -(justGivenDays - 1), to: today) ?? today
        return calendar.startOfDay(for: start)
    }

    /// The start of this school week: Monday's first moment, the Monday on
    /// or before `now`. On Saturday and Sunday it is the Monday just past,
    /// so the weekend still shows the week's finished work. Worked out from
    /// the weekday rather than the calendar's week, whose first day follows
    /// the locale (Sunday in the US).
    static func weekStart(now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        // Gregorian weekdays run Sunday 1 to Saturday 7: Monday is 2.
        let weekday = calendar.component(.weekday, from: today)
        let daysSinceMonday = (weekday + 5) % 7
        let monday = calendar.date(byAdding: .day, value: -daysSinceMonday, to: today) ?? today
        return calendar.startOfDay(for: monday)
    }

    /// The column hint under each title.
    static func hint(for column: Column, now: Date, calendar: Calendar) -> String {
        switch column {
        case .justGiven:
            return "Given in the last week, no check-in yet"
        case .workingOnIt:
            // From August to October nothing is old yet (`oldCutoff`).
            let hasOld = ChildrenWorkRules.oldCutoff(now: now, calendar: calendar) != .distantPast
            return hasOld
                ? "Oldest first. Orange means past due or from before November"
                : "Oldest first. Orange means past due"
        case .needsACheck:
            return "Ready for you to look at, then mark done"
        case .doneThisWeek:
            return "Crossed out. Moves to History on Monday"
        }
    }

    // MARK: - The date line

    /// How the date line is colored.
    enum Tone: Equatable, Sendable {
        case plain
        /// Past due, or old under the Work page's rule: orange.
        case late
        /// Done this week: green.
        case done
    }

    struct DateLine: Equatable, Sendable {
        let text: String
        let tone: Tone
    }

    /// Whether open work is late: its due day has passed, or it was given
    /// before the old-work cutoff (`ChildrenWorkRules.isOld`).
    static func isLate(dueAt: Date?, givenOn: Date?, now: Date, calendar: Calendar) -> Bool {
        if let dueAt, dueAt < calendar.startOfDay(for: now) { return true }
        let cutoff = ChildrenWorkRules.oldCutoff(now: now, calendar: calendar)
        return ChildrenWorkRules.isOld(givenOn: givenOn, cutoff: cutoff)
    }

    /// The days a card's date line is made from.
    struct Dates: Equatable, Sendable {
        var givenOn: Date?
        var dueAt: Date?
        var completedAt: Date?
        /// A book club's due day is the day it meets.
        var isBookClub = false
    }

    /// The card's date: "Dec 14" for work done this week, "Due Tue" or
    /// "Meets Mon" for work with a due day, "Given Fri" for work just given,
    /// else "Since Oct 8". A day within a week either side of today is named
    /// by its weekday.
    static func dateLine(
        column: Column, dates: Dates, now: Date, calendar: Calendar, locale: Locale = .current
    ) -> DateLine? {
        if column == .doneThisWeek {
            guard let completedAt = dates.completedAt else { return nil }
            return DateLine(text: monthDay(completedAt, calendar: calendar, locale: locale), tone: .done)
        }
        let late = isLate(dueAt: dates.dueAt, givenOn: dates.givenOn, now: now, calendar: calendar)
        let tone: Tone = late ? .late : .plain
        if let dueAt = dates.dueAt {
            let day = dayName(dueAt, now: now, calendar: calendar, locale: locale)
            return DateLine(text: dates.isBookClub ? "Meets \(day)" : "Due \(day)", tone: tone)
        }
        guard let givenOn = dates.givenOn else { return nil }
        if column == .justGiven {
            return DateLine(text: "Given \(dayName(givenOn, now: now, calendar: calendar, locale: locale))", tone: tone)
        }
        return DateLine(text: "Since \(monthDay(givenOn, calendar: calendar, locale: locale))", tone: tone)
    }

    /// "Tue" within six days either side of today, else "Oct 8".
    static func dayName(_ date: Date, now: Date, calendar: Calendar, locale: Locale) -> String {
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)
        ).day ?? .max
        guard abs(days) < 7 else { return monthDay(date, calendar: calendar, locale: locale) }
        return date.formatted(style(calendar: calendar, locale: locale).weekday(.abbreviated))
    }

    private static func monthDay(_ date: Date, calendar: Calendar, locale: Locale) -> String {
        date.formatted(style(calendar: calendar, locale: locale).month(.abbreviated).day())
    }

    private static func style(calendar: Calendar, locale: Locale) -> Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
    }

    // MARK: - The count

    /// How far along work with parts is.
    enum Progress: Equatable, Sendable {
        /// A row several children share: how many have finished their part.
        case parts(done: Int, of: Int)
        /// Longer work: the stage it's at, counting from 1.
        case stages(at: Int, of: Int)
        /// Work with steps of its own.
        case steps(done: Int, of: Int)
    }

    /// "4/6 children", "2/5 stages", "3/4 steps"; nil for nothing to count.
    static func countLine(_ progress: Progress?) -> String? {
        switch progress {
        case let .parts(done, total) where total > 1: "\(done)/\(total) children"
        case let .stages(at, total) where total > 0: "\(min(at, total))/\(total) stages"
        case let .steps(done, total) where total > 0: "\(done)/\(total) steps"
        default: nil
        }
    }

    // MARK: - Filtering

    /// Whether a card shows under the chosen kind chip and the search field.
    /// The search matches the card's title, its lesson, its kind and its
    /// children's names, as the field's prompt promises ("Search children,
    /// lessons, or work").
    static func matches(
        kind: WorkKind?, filter: ChildrenWorkRules.Filter, searchText: String, searchable: [String]
    ) -> Bool {
        guard filter.matches(kind) else { return false }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return searchable.contains { $0.localizedStandardContains(query) }
    }
}
