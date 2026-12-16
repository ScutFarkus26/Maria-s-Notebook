// TodayHeaderText.swift
// The words Today's header says: the day's headline and date, and the
// attendance band's one line. Pure, so the tests pin them.

import Foundation

enum TodayHeaderText {

    /// The day in full: "Wednesday, September 23" (`TodayDayHeading`'s
    /// date, and the Schedules subheader's).
    static func subtitle(
        for date: Date,
        locale: Locale = .autoupdatingCurrent,
        calendar: Calendar = AppCalendar.shared
    ) -> String {
        date.formatted(
            Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
                .weekday(.wide)
                .month(.wide)
                .day()
        )
    }
}

/// How Today names the day it shows (2026-12-16: the date had been a small
/// grey window subtitle, so looking at another day was easy to miss). Mac:
/// a title-sized headline above the attendance band. iPhone and iPad: the
/// navigation title, plus a one-line "Not today" row with Back to Today.
struct TodayDayHeading: Equatable {
    enum Relation: Equatable { case today, tomorrow, yesterday, other }

    /// Where the shown day sits against the calendar's real today.
    let relation: Relation
    /// "Thursday, December 17".
    let dateText: String
    /// "Thu, Dec 17".
    let shortDateText: String
    /// Whether this is the day the Today button goes to (the nearest school
    /// day). On a weekend that is Monday, which then reads calmly.
    let isCurrentSchoolDay: Bool

    init(
        date: Date,
        now: Date,
        currentSchoolDay: Date,
        locale: Locale = .autoupdatingCurrent,
        calendar: Calendar = AppCalendar.shared
    ) {
        let shown = calendar.startOfDay(for: date)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: shown).day ?? 0
        switch days {
        case 0: relation = .today
        case 1: relation = .tomorrow
        case -1: relation = .yesterday
        default: relation = .other
        }
        dateText = TodayHeaderText.subtitle(for: date, locale: locale, calendar: calendar)
        shortDateText = date.formatted(
            Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
                .weekday(.abbreviated)
                .month(.abbreviated)
                .day()
        )
        isCurrentSchoolDay = shown == calendar.startOfDay(for: currentSchoolDay)
    }

    /// "Today", "Tomorrow", "Yesterday", or nothing for a farther day.
    var relativeWord: String? {
        switch relation {
        case .today: "Today"
        case .tomorrow: "Tomorrow"
        case .yesterday: "Yesterday"
        case .other: nil
        }
    }

    /// The headline: "Today · Wednesday, December 16",
    /// "Tomorrow · Thursday, December 17", or "Monday, December 21".
    var title: String {
        relativeWord.map { "\($0) · \(dateText)" } ?? dateText
    }

    /// Looking at a day other than the one the Today button goes to. The
    /// real today never counts, even when it isn't a school day.
    var showsNotToday: Bool { relation != .today && !isCurrentSchoolDay }

    /// The "Not today" pill, only where no relative word already says so.
    var showsNotTodayPill: Bool { showsNotToday && relativeWord == nil }

    /// The window's (and the iOS bar's) title: "Today" only on today itself,
    /// otherwise the short date, so the title never says Today about
    /// another day.
    var navigationTitle: String {
        relation == .today ? "Today" : shortDateText
    }

    /// The iOS bar's subtitle under `navigationTitle`: the full date on the
    /// current day; on another day the relative word, or "Not today".
    var phoneSubtitle: String {
        guard relation != .today else { return dateText }
        return showsNotToday ? (relativeWord ?? "Not today") : dateText
    }

    /// One VoiceOver line: "Tomorrow, Thursday, December 17, not today".
    var accessibilityLabel: String {
        let words = relativeWord.map { "\($0), \(dateText)" } ?? dateText
        return showsNotToday ? "\(words), not today" : words
    }
}

/// What the attendance band says: "19 here · 2 late · 3 absent", with the
/// absent (and left-early) children named. Names arrive already in
/// short-name format and in display order.
struct TodayAttendanceBandSummary: Equatable {
    var hereCount: Int
    var lateCount: Int
    var absentCount: Int
    var leftEarlyCount: Int
    var lateNames: [String] = []
    var absentNames: [String] = []
    var leftEarlyNames: [String] = []

    var hereText: String { "\(hereCount) here" }
    var lateText: String? { lateCount > 0 ? "\(lateCount) late" : nil }
    var absentText: String? { absentCount > 0 ? "\(absentCount) absent" : nil }
    var leftEarlyText: String? { leftEarlyCount > 0 ? "\(leftEarlyCount) left early" : nil }

    /// The late count's tooltip: who came in late, or just the count until
    /// the names have loaded.
    var lateHelp: String {
        guard let lateText else { return "" }
        return lateNames.isEmpty ? lateText : "Late: " + lateNames.joined(separator: ", ")
    }

    /// One VoiceOver line for the whole band:
    /// "19 here, 2 late, 3 absent: Chaviva F, Leora F, Zahava W".
    /// A group that names children is set off from the next by a semicolon,
    /// so the names never run into the following count.
    var accessibilityLabel: String {
        var groups: [(text: String, names: [String])] = [(hereText, [])]
        if let lateText { groups.append((lateText, lateNames)) }
        if let absentText { groups.append((absentText, absentNames)) }
        if let leftEarlyText { groups.append((leftEarlyText, leftEarlyNames)) }

        var label = ""
        var previousHadNames = false
        for group in groups {
            if !label.isEmpty { label += previousHadNames ? "; " : ", " }
            label += group.text
            if !group.names.isEmpty {
                label += ": " + group.names.joined(separator: ", ")
            }
            previousHadNames = !group.names.isEmpty
        }
        return label
    }
}
