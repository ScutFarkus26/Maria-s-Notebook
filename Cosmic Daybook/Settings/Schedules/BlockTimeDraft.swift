//
//  BlockTimeDraft.swift
//  Cosmic Daybook
//
//  What the Block time panel is filling in (Settings › Schedules): what it
//  is, who it's for, when, and how it repeats; the plain sentence under it
//  that says what Up next will do; and what it writes. Does not repeat is a
//  block for that one date (`TimetableService.addOneOff`); Every school day
//  and Every week on… are weekly blocks from that date on
//  (`TimetableService.addBlock`). Every other week isn't offered: a block
//  can only repeat every week.
//

import Foundation

struct BlockTimeDraft: Equatable {

    enum Who: Equatable {
        case wholeClass
        case someChildren
    }

    enum Repeats: String, CaseIterable, Identifiable {
        case never
        case everySchoolDay
        case everyWeek

        var id: String { rawValue }

        var label: String {
            switch self {
            case .never: "Does not repeat"
            case .everySchoolDay: "Every school day"
            case .everyWeek: "Every week on…"
            }
        }
    }

    /// Where it goes.
    enum Write: Equatable {
        /// A block on this date only.
        case oneDay(Date)
        /// A weekly block on each of these weekdays, from this date on.
        case weekly([Weekday], from: Date)
    }

    /// The names the panel offers with one tap.
    static let quickPicks = ["Lunch", "Recess", "Quiet time", "Assembly", "Trip"]

    var title = ""
    var who = Who.wholeClass
    var childIDs: Set<UUID> = []
    /// No lessons the whole day, from lessons start to clean-up.
    var wholeDay = false
    /// Minutes after midnight.
    var from: Int
    var to: Int
    var repeats = Repeats.never
    /// For Every week on….
    var weekdays: Set<Weekday> = []

    /// A new draft on `day`: an hour from 1:00, repeating on `day`'s weekday
    /// if Every week on… is picked.
    init(day: Date, calendar: Calendar = AppCalendar.shared) {
        from = 13 * 60
        to = 14 * 60
        weekdays = TimetableDay.weekday(of: day, calendar: calendar).map { [$0] } ?? []
    }

    var length: Int { to - from }

    /// What still stops Add Block, in a few words; nil when it can be added.
    var problem: String? {
        if who == .someChildren, childIDs.isEmpty { return "Choose the children it's for." }
        if repeats == .everyWeek, weekdays.isEmpty { return "Pick the days it repeats on." }
        if !wholeDay, to <= from { return "Pick an end time after the start." }
        if title.trimmed().isEmpty { return "Say what it is." }
        return nil
    }

    var canAdd: Bool { problem == nil }

    // MARK: - The sentence

    /// "Up next plans no lessons from 1:30 to 2:15 on Tuesday, Dec 22 only.",
    /// or what still has to be picked. `childNames` are the chosen children's
    /// short names, in roster order.
    func summary(
        day: Date, childNames: [String], calendar: Calendar = AppCalendar.shared, locale: Locale = .current
    ) -> String {
        if let problem { return problem }
        var lead = "Up next plans no lessons"
        if who == .someChildren { lead += " for " + Self.childList(childNames) }
        lead += wholeDay ? " all day" : " from \(TimetableDay.clockText(from)) to \(TimetableDay.clockText(to))"
        switch repeats {
        case .never:
            return lead + " on \(Self.dayText(day, calendar: calendar, locale: locale)) only."
        case .everySchoolDay:
            return lead + " every school day from \(Self.dateText(day, calendar: calendar, locale: locale)) on."
        case .everyWeek:
            let days = Self.weekdayList(weekdays)
            return lead + " on \(days), every week from \(Self.dateText(day, calendar: calendar, locale: locale)) on."
        }
    }

    /// "Maya S", "Maya S and Ezra K", "Maya S, Ezra K and 3 others".
    static func childList(_ names: [String]) -> String {
        guard names.count > 1 else { return names.first ?? "the children you pick" }
        if names.count > 3 { return "\(names[0]), \(names[1]) and \(names.count - 2) others" }
        return names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "")
    }

    /// "Tuesdays", "Tuesdays and Thursdays", in week order.
    static func weekdayList(_ days: Set<Weekday>) -> String {
        let plural = UpNextClassDay.schoolWeekOrder(days).map { $0.rawValue + "s" }
        guard plural.count > 1 else { return plural.first ?? "" }
        return plural.dropLast().joined(separator: ", ") + " and " + (plural.last ?? "")
    }

    /// "Tuesday, Dec 22".
    static func dayText(_ day: Date, calendar: Calendar, locale: Locale) -> String {
        day.formatted(style(calendar, locale).weekday(.wide).month(.abbreviated).day())
    }

    /// "Dec 22".
    static func dateText(_ day: Date, calendar: Calendar, locale: Locale) -> String {
        day.formatted(style(calendar, locale).month(.abbreviated).day())
    }

    private static func style(_ calendar: Calendar, _ locale: Locale) -> Date.FormatStyle {
        Date.FormatStyle(
            date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone
        )
    }

    // MARK: - Writing

    /// The block's values: its name, start and length (the whole day runs
    /// from `times.start` to clean-up), and the children for Some children,
    /// in `studentOrder`.
    func values(times: UpNextLedger.DayTimes, studentOrder: [UUID]) -> TimetableBlockValues {
        let start = wholeDay ? times.start : from
        let end = wholeDay ? times.cleanUp : to
        let children = who == .someChildren ? studentOrder.filter(childIDs.contains).map(\.uuidString) : []
        return TimetableBlockValues(
            startMinute: start, lengthMinutes: max(end - start, 5), title: title.trimmed(), studentIDs: children
        )
    }

    /// Where Add Block puts it, starting on `day`.
    func write(on day: Date, calendar: Calendar = AppCalendar.shared) -> Write {
        let day = calendar.startOfDay(for: day)
        switch repeats {
        case .never: return .oneDay(day)
        case .everySchoolDay: return .weekly(Weekday.schoolDays, from: day)
        case .everyWeek: return .weekly(UpNextClassDay.schoolWeekOrder(weekdays), from: day)
        }
    }
}
