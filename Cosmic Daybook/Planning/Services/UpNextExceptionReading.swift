//
//  UpNextExceptionReading.swift
//  Cosmic Daybook
//
//  The type-or-say box's reading of a sentence ("Naomi is out Wednesday
//  afternoons for OT") as an exception (plan "Up next rules in Settings",
//  step 4). What the on-device model fills in (`UpNextExceptionModelReader`)
//  or, when it can't, what plain word-spotting finds, arrives here as a
//  `Form` of words; the app, not the model, turns names into children on the
//  roster and asks when one name fits two. Pure, so it is tested without the
//  model.
//

import Foundation

nonisolated enum UpNextExceptionReading {
    /// The fields read from the sentence, all as words.
    struct Form: Sendable, Equatable {
        var kind = "unavailable"
        var names: [String] = []
        var span = "every_week"
        var weekday: String?
        var date: String?
        var until: String?
        /// For until_date: the first day, when the sentence gives a start.
        var from: String?
        var part = "all_day"
        var subject: String?
        var note: String?
    }

    /// A name that fits more than one child, with the children it fits.
    struct Question: Sendable, Equatable {
        var name: String
        var choices: [String]
    }

    struct Result: Sendable, Equatable {
        var exception: UpNextException
        /// Names that fit two or more children: the box asks which.
        var questions: [Question] = []
        /// Names that fit nobody on the roster.
        var unknown: [String] = []
    }

    /// A child on the roster: id and the words her name is made of.
    struct Child: Sendable, Equatable {
        var id: String
        var words: [String]
    }

    static let kinds = ["unavailable", "keep_apart", "keep_with", "two_in_half", "pause_subject"]
    static let spans = ["one_day", "every_week", "until_date"]
    static let parts = ["all_day", "morning", "afternoon"]
    static let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    // MARK: Form → exception

    static func exception(from form: Form, roster: [Child]) -> Result {
        var exception = UpNextException(kind: kind(form.kind), children: [])
        var result = Result(exception: exception)
        for name in form.names {
            let fits = children(named: name, in: roster)
            switch fits.count {
            case 0: result.unknown.append(name)
            case 1: exception.children.append(fits[0])
            default:
                exception.children.append(fits[0])
                result.questions.append(Question(name: name, choices: fits))
            }
        }
        exception.span = span(form.span)
        exception.part = part(form.part)
        // Monday to Friday only: the builder offers no weekend day.
        exception.weekday = form.weekday.flatMap(weekday).flatMap { (2...6).contains($0) ? $0 : nil }
        exception.day = form.date.flatMap(stamp)
        exception.until = form.until.flatMap(stamp)
        if exception.span == .oneDay, exception.day == nil { exception.span = .everyWeek }
        if exception.span == .untilDate, exception.until == nil { exception.span = .everyWeek }
        if exception.span == .untilDate {
            // A start, said as from or as the date: kept only when it comes before the end.
            let start = form.from.flatMap(stamp) ?? exception.day
            if let start, let end = exception.until, start <= end { exception.from = start }
            exception.day = nil
        }
        exception.subject = form.subject.flatMap(UpNextSubject.subject(forArea:))
        let note = form.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        exception.note = note.isEmpty ? nil : note
        // The teacher's own words, typed or said: not the assistant's
        // (`fromNote`, which `up_next_exceptions` sets itself).
        result.exception = exception
        return result
    }

    /// Every child whose name the words fit, by id: a whole first name,
    /// nickname or last name, or a first name and a last initial ("Maya S").
    static func children(named name: String, in roster: [Child]) -> [String] {
        let parts = name.split(whereSeparator: { $0 == " " || $0 == "." }).map { $0.lowercased() }
        guard let first = parts.first else { return [] }
        return roster.filter { child in
            let words = child.words.map { $0.lowercased() }
            guard words.contains(first) else { return false }
            guard parts.count > 1 else { return true }
            return parts.dropFirst().allSatisfy { part in words.contains { $0 == part || $0.hasPrefix(part) } }
        }
        .map(\.id)
    }

    private static func kind(_ word: String) -> UpNextException.Kind {
        switch word {
        case "keep_apart": .keepApart
        case "keep_with": .keepWith
        case "two_in_half": .twoInHalf
        case "pause_subject": .pauseSubject
        default: .unavailable
        }
    }

    private static func span(_ word: String) -> UpNextException.Span {
        switch word {
        case "one_day": .oneDay
        case "until_date": .untilDate
        default: .everyWeek
        }
    }

    private static func part(_ word: String) -> UpNextException.Part {
        switch word {
        case "morning": .morning
        case "afternoon": .afternoon
        default: .allDay
        }
    }

    /// 1 for Sunday … 7 for Saturday.
    static func weekday(_ word: String) -> Int? {
        let lower = word.lowercased()
        guard lower.count >= 3 else { return nil }
        return weekdays.firstIndex { $0.lowercased().hasPrefix(String(lower.prefix(3))) }.map { $0 + 1 }
    }

    /// A YYYY-MM-DD date, checked.
    private static func stamp(_ word: String) -> String? {
        let trimmed = word.trimmingCharacters(in: .whitespaces)
        return UpNextLedger.day(from: trimmed) == nil ? nil : trimmed
    }

    // MARK: Without the model

    /// What plain word-spotting finds in the sentence: the builder opens with
    /// it when Apple Intelligence is off or unsure.
    static func guess(from text: String, roster: [Child], today: Date,
                      calendar: Calendar = AppCalendar.shared) -> Form {
        let lower = text.lowercased()
        let words = lower.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        var form = Form()
        form.names = roster.compactMap { child in
            child.words.first { words.contains($0.lowercased()) }
        }
        .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        if lower.contains("apart") || lower.contains("separate") || lower.contains("not with") {
            form.kind = "keep_apart"
        } else if lower.contains("together") || lower.contains(" with ") && !lower.contains("out") {
            form.kind = "keep_with"
        } else if lower.contains("pause") || lower.contains("no more") || lower.contains("break from") {
            form.kind = "pause_subject"
        } else if lower.contains("two lessons") || lower.contains("2 lessons") || lower.contains("double") {
            form.kind = "two_in_half"
        }
        if lower.contains("morning") { form.part = "morning" }
        if lower.contains("afternoon") { form.part = "afternoon" }
        form.weekday = weekdays.first { words.contains($0.lowercased()) || words.contains($0.lowercased() + "s") }
        form.subject = UpNextSubject.allCases.first { words.contains($0.title.lowercased()) }?.title
        if words.contains("today") || words.contains("tomorrow") {
            let day = words.contains("today") ? today : calendar.date(byAdding: .day, value: 1, to: today) ?? today
            form.span = "one_day"
            form.date = UpNextLedger.dayString(day, calendar: calendar)
            form.weekday = nil
        }
        return form
    }
}
