//
//  UpNextException+Words.swift
//  Cosmic Daybook
//
//  An exception as one plain sentence ("Naomi isn't available on Wednesday
//  afternoons, every week"), for the Exceptions page and Claude's
//  `up_next_exceptions`.
//

import Foundation

nonisolated extension UpNextException {

    /// "Wednesday", from 1 Sunday … 7 Saturday.
    static func weekdayName(_ weekday: Int) -> String {
        let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        return names.indices.contains(weekday - 1) ? names[weekday - 1] : "that day"
    }

    /// What it does, after the child's name: "isn't available on Wednesday afternoons".
    func what(names: (String) -> String) -> String {
        let other = children.count > 1 ? names(children[1]) : "another child"
        switch kind {
        case .unavailable:
            return "isn't available" + when(plural: true)
        case .keepApart:
            return "and \(other) are never in the same group"
        case .keepWith:
            return "and \(other) go together when they can"
        case .twoInHalf:
            let half = part == .afternoon ? "afternoon" : "morning"
            switch span {
            case .oneDay:
                let dayWords = day.flatMap { UpNextLedger.day(from: $0) }.map(Self.shortDate) ?? "one day"
                return "may have two lessons in the \(half) on \(dayWords)"
            case .everyWeek, .untilDate:
                guard let weekday else { return "may have two lessons in one \(half)" }
                return "may have two lessons on \(Self.weekdayName(weekday)) \(half)s"
            }
        case .pauseSubject:
            return "pauses \(subject?.title ?? "a subject")"
        case .moveUp:
            return "goes first among the children due" + (subject.map { " in \($0.title)" } ?? "")
        case .moveDown:
            return "goes last among the children due" + (subject.map { " in \($0.title)" } ?? "")
        case .onlyIn:
            let others = children.dropFirst().map(names)
            let with = others.isEmpty ? "" : " (with " + others.formatted(.list(type: .and)) + ")"
            return "has \(subject?.title ?? "a subject") only" + dayWords() + with
        case .notOn:
            return "has no " + (subject.map { "\($0.title) " } ?? "") + "lessons" + dayWords()
        case .atMostPerWeek:
            let count = perWeek ?? 1
            return "has at most \(count) \(subject?.title ?? "") lesson\(count == 1 ? "" : "s") a week"
        }
    }

    /// " on Mondays and Wednesdays in the morning", " in the afternoon", "".
    private func dayWords() -> String {
        let names = (days ?? []).map { Self.weekdayName($0) + "s" }
        let on = names.isEmpty ? "" : " on " + names.formatted(.list(type: .and))
        let partWords = part == .allDay ? "" : (part == .morning ? " in the morning" : " in the afternoon")
        return on + partWords
    }

    /// " until she catches up with her group", or "" with no end of its own.
    func endWords() -> String {
        endsWhen.map { " until \($0.title)" } ?? ""
    }

    /// " on Wednesday afternoons", " on Dec 17 in the morning", " all day".
    private func when(plural: Bool) -> String {
        let partWords = part == .allDay ? "" : (part == .morning ? " morning" : " afternoon")
        switch span {
        case .oneDay:
            let dayWords = day.flatMap { UpNextLedger.day(from: $0) }.map(Self.shortDate) ?? "one day"
            return " on \(dayWords)" + (part == .allDay ? "" : " in the\(partWords)")
        case .everyWeek, .untilDate:
            guard let weekday else { return part == .allDay ? "" : " in the\(partWords)s" }
            return " on \(Self.weekdayName(weekday))" + (part == .allDay ? "s" : "\(partWords)s")
        }
    }

    /// "every week", "Dec 17 only", "until Dec 23", "ended Dec 4".
    func howLong(today: Date, calendar: Calendar = AppCalendar.shared) -> String {
        if hasEnded(before: today, calendar: calendar), let last = lastDay.flatMap({ UpNextLedger.day(from: $0) }) {
            return endedReason ?? "ended \(Self.shortDate(last))"
        }
        switch span {
        case .oneDay: return (day.flatMap { UpNextLedger.day(from: $0) }.map(Self.shortDate) ?? "one day") + " only"
        case .everyWeek:
            if let endsWhen { return "until \(endsWhen.title)" }
            return kind == .unavailable || kind == .twoInHalf ? "every week" : "until removed"
        case .untilDate:
            let start = from.flatMap { UpNextLedger.day(from: $0) }.map { "from \(Self.shortDate($0)) " } ?? ""
            let date = until.flatMap { UpNextLedger.day(from: $0) }.map(Self.shortDate) ?? "a date"
            return start + "until " + date + (endsWhen.map { ", or until \($0.title)" } ?? "")
        }
    }

    /// The whole sentence: "Naomi isn't available on Wednesday afternoons (every week)."
    func sentence(names: (String) -> String, today: Date) -> String {
        let who = children.first.map(names) ?? "A child"
        let why = note.map { " (\($0))" } ?? ""
        return "\(who) \(what(names: names))\(why), \(howLong(today: today))."
    }

    static func shortDate(_ day: Date) -> String {
        day.formatted(.dateTime.month(.abbreviated).day())
    }

    /// Which school days of this week it holds on: "In force this week on
    /// Wednesday." (Monday to Friday of the week `today` falls in.)
    func thisWeek(today: Date, calendar: Calendar = AppCalendar.shared) -> String {
        let start = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
            .filter { (2...6).contains(calendar.component(.weekday, from: $0)) && holds(on: $0, calendar: calendar) }
        guard !days.isEmpty else { return "Not in force this week." }
        if days.count == 5 { return "In force every school day this week." }
        let names = days.map { Self.weekdayName(calendar.component(.weekday, from: $0)) }
        return "In force this week on " + names.formatted(.list(type: .and)) + "."
    }
}
