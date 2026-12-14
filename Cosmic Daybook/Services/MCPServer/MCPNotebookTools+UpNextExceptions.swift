//
//  MCPNotebookTools+UpNextExceptions.swift
//  Cosmic Daybook
//
//  `up_next_exceptions` (plans "Up next rules in Settings", step 3, and "Up
//  next in three layers", step 7): the special cases of Settings › Up next
//  for Claude. List them, suggest one (waits for the teacher's Add it), add
//  one (only when the teacher allowed the assistant to, or said yes in the
//  chat), end one, turn it back on, or remove it. Written through the same
//  ledger the page writes (`UpNextLedger+Exceptions`, `UpNextLedger+Assistant`).
//

import CoreData
import Foundation

extension MCPNotebookTools {

    /// The names Claude uses for each kind.
    private static let exceptionKinds: [(name: String, kind: UpNextException.Kind)] = [
        ("unavailable", .unavailable), ("keep_apart", .keepApart), ("keep_with", .keepWith),
        ("two_in_half", .twoInHalf), ("pause_subject", .pauseSubject), ("move_up", .moveUp),
        ("move_down", .moveDown), ("only_in", .onlyIn), ("not_on", .notOn), ("at_most_per_week", .atMostPerWeek)
    ]

    /// The names Claude uses for each end.
    private static let exceptionEnds: [(name: String, ends: UpNextException.EndsWhen)] = [
        ("caught_up", .caughtUp), ("lesson_given", .lessonGiven), ("mastered", .mastered),
        ("practice_caught_up", .practiceCaughtUp), ("work_finished", .workFinished),
        ("back_in_school", .backInSchool)
    ]

    static func upNextExceptionsTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "up_next_exceptions",
            title: "Up Next Exceptions",
            description: "Danny's Up next special cases: they beat Up next's rules until they end, but only for "
                + "the lessons Up next picks itself, never for his own plans, and never over the basics "
                + "(fixed blocks, absences, group size, strand order). Build one from these blocks only. Kinds: "
                + "unavailable (a child isn't available on a weekday or a date, morning, afternoon or all day), "
                + "keep_apart and keep_with (two children), two_in_half (a child may have two lessons in one "
                + "half day; morning, the default, or afternoon), pause_subject (a subject paused for a child), "
                + "move_up and move_down (a child goes first or last among the children due, in a subject or "
                + "all), only_in (a subject only on some weekdays or in one part of the day, for one or "
                + "several children), not_on (no lessons, or none in a subject, on some weekdays or in a part of "
                + "the day), at_most_per_week (at most per_week lessons in a subject). How long: one_day (give "
                + "date; a date with no how_long is one_day), every_week (ongoing until turned off; unavailable "
                + "and two_in_half need a weekday, or weekday every_school_day), until_date (give until, and "
                + "from if it starts later). It can also end on its own: ends_when caught_up, lesson_given, "
                + "mastered (both need lesson_id, an id or the lesson's name), practice_caught_up, "
                + "work_finished (needs work_id) or back_in_school; each kind allows only some. "
                + "Actions: list (the default) shows special cases with who added them, whether each is on, "
                + "ended or overruled by a newer one, how long or why it ended, and its id, plus the "
                + "suggestions waiting; suggest saves a suggestion that waits for the teacher's Add it in "
                + "Settings › Up next; add saves a real special case, but only when the teacher allowed the "
                + "assistant to add them in Settings › Up next, or said yes in this chat (then pass "
                + "teacher_confirmed true); otherwise add saves a suggestion instead and says so; end stops "
                + "one today (off is the same); on turns an ended one back on; remove deletes one, or a "
                + "suggestion. Never write your own rules: if the blocks can't say it, add an idea with "
                + "up_next_settings action idea. Special cases you add show \"added by your assistant\" in the app.",
            inputSchema: [
                "type": "object",
                "properties": [
                    "action": ["type": "string", "enum": ["list", "suggest", "add", "end", "off", "on", "remove"]],
                    "kind": [
                        "type": "string",
                        "enum": .array(exceptionKinds.map { .string($0.name) })
                    ],
                    "students": [
                        "type": "array", "items": ["type": "string"],
                        "description": "One child's name; two for keep_apart and keep_with; several for only_in"
                    ],
                    "how_long": ["type": "string", "enum": ["one_day", "every_week", "until_date"]],
                    "weekday": [
                        "type": "string",
                        "description": "Monday … Friday, or every_school_day, for every_week or until_date"
                    ],
                    "weekdays": [
                        "type": "array", "items": ["type": "string"],
                        "description": "Monday … Friday names, for only_in and not_on"
                    ],
                    "per_week": ["type": "integer", "description": "For at_most_per_week: how many lessons a week"],
                    "date": ["type": "string", "description": "YYYY-MM-DD, for one_day"],
                    "until": ["type": "string", "description": "YYYY-MM-DD, the last day, for until_date"],
                    "from": [
                        "type": "string", "description": "YYYY-MM-DD, the first day, for until_date (else from today)"
                    ],
                    "part": ["type": "string", "enum": ["all_day", "morning", "afternoon"]],
                    "subject": [
                        "type": "string", "enum": .array(UpNextSubject.allCases.map { .string($0.rawValue) }),
                        "description": .string("For pause_subject, only_in and at_most_per_week; optional for move_up, "
                            + "move_down and not_on")
                    ],
                    "ends_when": [
                        "type": "string", "enum": .array(exceptionEnds.map { .string($0.name) }),
                        "description": "It ends on its own when this is met"
                    ],
                    "lesson_id": [
                        "type": "string", "description": "A lesson id or name, for ends_when lesson_given or mastered"
                    ],
                    "work_id": ["type": "string", "description": "A work id, for ends_when work_finished"],
                    "teacher_confirmed": [
                        "type": "boolean",
                        "description": "For add: true only when the teacher said yes to this exact case in this chat"
                    ],
                    "note": ["type": "string", "description": "A few words of why, such as \"dentist\""],
                    "id": [
                        "type": "string", "description": "The special case's or suggestion's id, for end, on and remove"
                    ]
                ]
            ],
            annotations: .write,
            handler: { arguments in
                let modelContext = context()
                return try upNextExceptions(
                    arguments, in: modelContext, base: .synced, permission: UpNextAssistant.permission
                )
            }
        )
    }

    /// `base` is the key-value ledger and `permission` what the teacher
    /// allowed the assistant: tests pass their own.
    static func upNextExceptions(
        _ arguments: [String: JSONValue], in modelContext: NSManagedObjectContext,
        base: UpNextLedger, permission: UpNextAssistantPermission, now: Date = Date()
    ) throws -> String {
        // The key-value copy the ledger writes beside the records, put back if the save fails.
        let keyValue = base.forClass(of: modelContext)
        let ledger = keyValue.withRecords(in: modelContext)
        let keyValueBefore = keyValue.read(UpNextLedger.exceptionsKey)
        let calendar = AppCalendar.shared
        let today = AppCalendar.startOfDay(now)
        let all = DataQueryService(context: modelContext).fetchAllStudents(excludeWithdrawn: false)
        let names = Dictionary(
            all.compactMap { student in student.id.map { ($0.uuidString.uppercased(), student.shortName) } },
            uniquingKeysWith: { first, _ in first }
        )
        let name = { (id: String) in names[id.uppercased()] ?? "A child" }
        let action = arguments["action"]?.stringValue?.trimmed().lowercased() ?? "list"
        var reply: String
        switch action {
        case "list":
            return listExceptions(ledger, today: today, calendar: calendar, name: name)
        case "suggest":
            let suggestion = try newException(arguments, today: today, in: modelContext)
            ledger.saveSuggestion(suggestion)
            reply = "Suggested: \(suggestion.sentence(names: name, today: today)) "
                + "It waits for the teacher's Add it in Settings › Up next; it changes nothing until then."
        case "add":
            var exception = try newException(arguments, today: today, in: modelContext)
            let confirmed = arguments["teacher_confirmed"]?.boolValue == true
            if permission >= .addSpecialCases || confirmed {
                exception.addedAt = now
                let overruled = ledger.exceptions.filter {
                    !$0.hasEnded(before: today, calendar: calendar) && exception.clashes(with: $0)
                }
                ledger.saveException(exception)
                reply = "Added: \(exception.sentence(names: name, today: today))"
                if !overruled.isEmpty {
                    reply += " It overrules, being newer: "
                        + overruled.map { $0.sentence(names: name, today: today) }.joined(separator: " ")
                }
            } else {
                ledger.saveSuggestion(exception)
                reply = "Saved as a suggestion, not a special case, because the teacher has the assistant set to "
                    + "only suggest: \(exception.sentence(names: name, today: today)) It waits for the teacher's "
                    + "Add it in Settings › Up next. If the teacher says yes to it in this chat, call add again "
                    + "with teacher_confirmed true (and remove this suggestion by its id)."
            }
        case "end", "off", "on", "remove":
            let id = try requireString(arguments, "id")
            let found = ledger.exceptions.first { $0.id.caseInsensitiveCompare(id) == .orderedSame }
            guard var exception = found else {
                if let suggestion = ledger.suggestedExceptions.first(where: {
                    $0.id.caseInsensitiveCompare(id) == .orderedSame
                }) {
                    guard action == "remove" else {
                        throw MCPToolError("That id is a suggestion, which isn't in force yet. Remove it instead.")
                    }
                    ledger.removeSuggestion(id: suggestion.id)
                    reply = "Removed the suggestion: \(suggestion.sentence(names: name, today: today))"
                    break
                }
                throw MCPToolError("No special case or suggestion has that id. List them first.")
            }
            switch action {
            case "end", "off":
                let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
                exception.endedOn = UpNextLedger.dayString(yesterday)
                ledger.saveException(exception)
                reply = "Ended: \(exception.sentence(names: name, today: today))"
            case "on":
                guard let back = exception.turnedBackOn(today: today) else {
                    throw MCPToolError(
                        "Its day has passed, so it can't simply go back on. Add it again with the day it's for."
                    )
                }
                exception = back
                ledger.saveException(exception)
                reply = "Turned back on: \(exception.sentence(names: name, today: today))"
            default:
                ledger.removeException(id: exception.id)
                reply = "Removed: \(exception.sentence(names: name, today: today))"
            }
        default:
            throw MCPToolError("action is list, suggest, add, end, on or remove.")
        }
        guard !modelContext.hasChanges || modelContext.safeSave() else {
            if keyValue.read(UpNextLedger.exceptionsKey) != keyValueBefore {
                keyValue.write(UpNextLedger.exceptionsKey, keyValueBefore.isEmpty ? nil : keyValueBefore)
            }
            throw MCPToolError("The change could not be saved.")
        }
        return reply
    }

    /// Each special case with who added it, whether it is on, ended or
    /// overruled, how long or why it ended and its id, then the suggestions.
    private static func listExceptions(
        _ ledger: UpNextLedger, today: Date, calendar: Calendar, name: (String) -> String
    ) -> String {
        let shown = ledger.exceptions.filter { !$0.isLetGo(on: today, calendar: calendar) }
        let overruled = UpNextException.overruled(shown.filter { !$0.hasEnded(before: today, calendar: calendar) })
        let lines = shown.map { exception -> String in
            let author = exception.isFromAssistant ? "added by your assistant" : "added by you"
            let state = exception.hasEnded(before: today, calendar: calendar) ? "ended"
                : overruled[exception.id].map { "overruled by a newer one [id=\($0)]" } ?? "on"
            return "\(exception.sentence(names: name, today: today)) [id=\(exception.id)] (\(author); \(state))"
        }
        let pairs = ledger.pairs.map {
            "\(name($0.first)) and \(name($0.second)): \($0.kind.title.lowercased()) (set before special cases)."
        }
        let suggestions = ledger.suggestedExceptions.map {
            "\($0.sentence(names: name, today: today)) [id=\($0.id)] (suggested by your assistant; "
                + "waits for the teacher's Add it)"
        }
        let all = lines + pairs
        var text = all.isEmpty ? "No special cases." : all.joined(separator: "\n")
        if !suggestions.isEmpty { text += "\n\nSuggestions waiting:\n" + suggestions.joined(separator: "\n") }
        return text
    }

    private static func newException(
        _ arguments: [String: JSONValue], today: Date, in modelContext: NSManagedObjectContext
    ) throws -> UpNextException {
        let kindName = arguments["kind"]?.stringValue?.trimmed().lowercased() ?? ""
        guard let kind = exceptionKinds.first(where: { $0.name == kindName })?.kind else {
            throw MCPToolError("Say which kind: " + exceptionKinds.map(\.name).joined(separator: ", ") + ".")
        }
        let students = try stringArrayArgument(arguments, "students").map {
            try resolveStudent(named: $0, in: modelContext)
        }
        var lessonID: String?
        if let reference = (arguments["lesson_id"] ?? arguments["lesson"])?.stringValue?.trimmed(), !reference.isEmpty {
            lessonID = try resolveLessonReference(reference, in: modelContext).id?.uuidString
        }
        return try upNextException(
            from: arguments, kind: kind, children: students.compactMap { $0.id?.uuidString },
            today: today, lessonID: lessonID
        )
    }

    /// A weekday name (or its first three letters) as 2 Monday … 6 Friday.
    private static func schoolWeekday(_ text: String) throws -> Int {
        let word = text.trimmed().lowercased()
        let index = word.count < 3 ? nil : (2...6).first {
            UpNextException.weekdayName($0).lowercased().hasPrefix(String(word.prefix(3)))
        }
        guard let index else { throw MCPToolError("A weekday is a school day, Monday to Friday.") }
        return index
    }

    /// The exception `add` and `suggest` save, from its arguments and the
    /// children's ids: a date with no how_long is that one day, two in a
    /// half day is the morning unless it says the afternoon, a weekly
    /// absence or allowance needs its weekday (or every_school_day), and it
    /// is saved as the builder saves it (`UpNextException.normalized`).
    /// `lessonID` is the lesson `lesson_id` named, already resolved.
    static func upNextException(
        from arguments: [String: JSONValue], kind: UpNextException.Kind, children: [String], today: Date,
        lessonID: String? = nil
    ) throws -> UpNextException {
        var exception = UpNextException(kind: kind, children: children)
        exception.fromNote = true
        if let note = arguments["note"]?.stringValue?.trimmed(), !note.isEmpty { exception.note = note }
        let spans: [String: UpNextException.Span] = [
            "one_day": .oneDay, "every_week": .everyWeek, "until_date": .untilDate
        ]
        let date = try dayArgument(arguments, "date")
        let until = try dayArgument(arguments, "until")
        let from = try dayArgument(arguments, "from")
        if let howLong = arguments["how_long"]?.stringValue?.trimmed(), !howLong.isEmpty {
            guard let span = spans[howLong] else {
                throw MCPToolError("how_long is one_day, every_week or until_date.")
            }
            exception.span = span
        } else {
            exception.span = until != nil ? .untilDate : date != nil ? .oneDay : .everyWeek
        }
        let parts: [String: UpNextException.Part] = ["all_day": .allDay, "morning": .morning, "afternoon": .afternoon]
        exception.part = arguments["part"]?.stringValue.flatMap { parts[$0] } ?? .allDay
        var everySchoolDay = false
        var days: [Int] = []
        if let weekday = arguments["weekday"]?.stringValue?.trimmed().lowercased(), !weekday.isEmpty {
            if ["every_school_day", "every school day", "every day"].contains(weekday) {
                everySchoolDay = true
            } else {
                days.append(try schoolWeekday(weekday))
            }
        }
        days += try stringArrayArgument(arguments, "weekdays").map(schoolWeekday)
        if kind == .onlyIn || kind == .notOn {
            exception.weekdays = days.isEmpty ? nil : Array(Set(days)).sorted()
        } else if days.count > 1 {
            throw MCPToolError("Several weekdays are for only_in and not_on. Give one weekday, or add one a day.")
        } else {
            exception.weekday = days.first
        }
        if let date { exception.day = UpNextLedger.dayString(date) }
        if let until { exception.until = UpNextLedger.dayString(until) }
        if let from { exception.from = UpNextLedger.dayString(from) }
        if exception.span == .oneDay, exception.day == nil { exception.day = UpNextLedger.dayString(today) }
        if let subject = arguments["subject"]?.stringValue?.trimmed().lowercased(), !subject.isEmpty {
            guard let known = UpNextSubject(rawValue: subject) else {
                throw MCPToolError("subject is " + UpNextSubject.allCases.map(\.rawValue).joined(separator: ", ") + ".")
            }
            exception.subject = known
        }
        exception.perWeek = arguments["per_week"]?.intValue
        try applyEnd(arguments, to: &exception, lessonID: lessonID)
        if exception.span == .everyWeek, kind == .unavailable || kind == .twoInHalf,
           exception.weekday == nil, !everySchoolDay {
            throw MCPToolError(
                "Say which weekday it's on (Monday to Friday), or weekday every_school_day for every school day."
            )
        }
        exception = exception.normalized()
        guard exception.isComplete else { throw MCPToolError(missing(in: exception)) }
        return exception
    }

    /// `ends_when`, `lesson_id` and `work_id`, checked against the kind.
    private static func applyEnd(
        _ arguments: [String: JSONValue], to exception: inout UpNextException, lessonID: String?
    ) throws {
        guard let word = arguments["ends_when"]?.stringValue?.trimmed().lowercased(), !word.isEmpty else { return }
        guard let ends = exceptionEnds.first(where: { $0.name == word })?.ends else {
            throw MCPToolError("ends_when is " + exceptionEnds.map(\.name).joined(separator: ", ") + ".")
        }
        let choices = UpNextException.EndsWhen.choices(for: exception.kind)
        guard choices.contains(ends) else {
            let allowed = exceptionEnds.filter { choices.contains($0.ends) }.map(\.name)
            throw MCPToolError(
                allowed.isEmpty
                    ? "This kind has no end of its own. Use how_long and until to end it on a date."
                    : "That end doesn't fit this kind. It can end when: " + allowed.joined(separator: ", ") + "."
            )
        }
        exception.endsWhen = ends
        if ends == .lessonGiven || ends == .mastered {
            guard let lessonID else {
                throw MCPToolError("ends_when \(word) needs lesson_id: the lesson's id or its name.")
            }
            exception.lessonID = lessonID
        }
        if ends == .workFinished {
            guard let workID = arguments["work_id"]?.stringValue?.trimmed(), UUID(uuidString: workID) != nil else {
                throw MCPToolError("ends_when work_finished needs work_id: the work's id.")
            }
            exception.workID = workID.uppercased()
        }
    }

    /// What an incomplete exception is missing, in one plain sentence.
    private static func missing(in exception: UpNextException) -> String {
        let kind = exception.kind
        if kind.isPair { return "Give exactly two different children." }
        if kind.allowsSeveral, exception.children.isEmpty { return "Give one or more children." }
        if !kind.allowsSeveral, Set(exception.children).count != 1 { return "Give one child." }
        if kind.needsSubject, exception.subject == nil {
            return "Say which subject: " + UpNextSubject.allCases.map(\.rawValue).joined(separator: ", ") + "."
        }
        if kind == .onlyIn || kind == .notOn {
            return "Say which weekdays (weekdays) or which part of the day (part)."
        }
        if kind == .atMostPerWeek { return "Say how many lessons a week with per_week (1 or more)." }
        if exception.span == .untilDate { return "Give the last day as until (YYYY-MM-DD), on or after from." }
        return "Give one child."
    }
}
