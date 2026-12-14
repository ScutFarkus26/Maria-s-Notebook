//
//  MCPNotebookTools+UpNextExceptions.swift
//  Cosmic Daybook
//
//  `up_next_exceptions` (plans "Up next rules in Settings", step 3, and "Up
//  next in three layers", step 7): the special cases of Settings › Up next
//  for Claude. List them, suggest one (waits for the teacher's Add it), add
//  one (only when the teacher allowed the assistant to, or said yes in the
//  chat), end one, turn it back on, or remove it. Ending or removing the
//  teacher's own, and turning any back on, need the same yes. Written through
//  the same ledger the page writes (`UpNextLedger+Exceptions`,
//  `UpNextLedger+Assistant`). The arguments are read and checked in
//  `+UpNextExceptionArguments`.
//

import CoreData
import Foundation

extension MCPNotebookTools {

    static func upNextExceptionsTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "up_next_exceptions",
            title: "Up Next Exceptions",
            description: exceptionsDescription,
            inputSchema: exceptionsSchema,
            annotations: .write,
            handler: { arguments in
                try undoingOnFailure(context()) { modelContext in
                    try upNextExceptions(
                        arguments, in: modelContext, base: .synced, permission: UpNextAssistant.permission
                    )
                }
            }
        )
    }

    private static let exceptionsDescription: String =
        "The teacher's Up next special cases: they beat Up next's rules until they end, but only for "
            + "the lessons Up next picks itself, never for the teacher's own plans, and never over the basics "
            + "(fixed blocks, absences, group size, strand order). Build one from these blocks only. Kinds: "
            + "unavailable (a child isn't available on a weekday or a date, morning, afternoon or all day), "
            + "keep_apart and keep_with (two children), two_in_half (a child may have two lessons in one "
            + "half day; morning, the default, or afternoon), pause_subject (a subject paused for a child), "
            + "move_up and move_down (a child goes first or last among the children due, in a subject or "
            + "all), only_in (a subject only on some weekdays or in one part of the day, for one or "
            + "several children), not_on (no lessons, or none in a subject, on some weekdays or in a part of "
            + "the day), at_most_per_week (at most per_week lessons in a subject, 1 to 10). How long: one_day "
            + "(give date, today or later; a date with no how_long is one_day), every_week (ongoing until "
            + "turned off; unavailable and two_in_half need a weekday, or weekday every_school_day), "
            + "until_date (give until, and from if it starts later). It can also end on its own: ends_when "
            + "caught_up, lesson_given, mastered (both need lesson_id, an id or the lesson's name, one the "
            + "child hasn't had or mastered yet), practice_caught_up, work_finished (needs work_id, a work "
            + "the child is on and hasn't finished) or back_in_school; each kind allows only some. An "
            + "argument the kind or how_long can't use is refused, never dropped. "
            + "Actions: list (the default) shows special cases with who added them, whether each is on, "
            + "ended or overruled by a newer one, how long or why it ended, the lesson or work it waits for, "
            + "and its id, plus the suggestions waiting; suggest saves a suggestion that waits for the "
            + "teacher's Add it in Settings › Up next; add saves a real special case, but only when the "
            + "teacher allowed the assistant to add them in Settings › Up next, or said yes in this chat "
            + "(then pass teacher_confirmed true; a matching suggestion then goes by itself); otherwise add "
            + "saves a suggestion instead and says so. The same one twice is never saved twice. end stops "
            + "one today (off is the same); on turns an ended one back on; remove deletes one, or a "
            + "suggestion. on, and end or remove of a special case the teacher added, need the same "
            + "permission or teacher_confirmed true; the assistant's own can be ended or removed freely. "
            + "Never write your own rules: if the blocks can't say it, add an idea with up_next_settings "
            + "action idea. Special cases you add show \"added by your assistant\" in the app."

    private static var exceptionsSchema: JSONValue {
        [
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
                "per_week": [
                    "type": "integer", "description": "For at_most_per_week: how many lessons a week, 1 to 10"
                ],
                "date": ["type": "string", "description": "YYYY-MM-DD, today or later, for one_day"],
                "until": [
                    "type": "string", "description": "YYYY-MM-DD, the last day, today or later, for until_date"
                ],
                "from": [
                    "type": "string", "description": "YYYY-MM-DD, the first day, for until_date (else from today)"
                ],
                "part": [
                    "type": "string", "enum": ["all_day", "morning", "afternoon"],
                    "description": "For unavailable, two_in_half, only_in and not_on"
                ],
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
                    "description": .string("For add and on, and for end or remove of a special case the "
                        + "teacher added: true only when the teacher said yes to this exact change in this chat")
                ],
                "note": ["type": "string", "description": "A few words of why, such as \"dentist\""],
                "id": [
                    "type": "string", "description": "The special case's or suggestion's id, for end, on and remove"
                ]
            ]
        ]
    }

    /// `base` is the key-value ledger and `permission` what the teacher
    /// allowed the assistant: tests pass their own. Every refusal comes
    /// before the first write; a failed save puts the key-value copy back
    /// (the tool's `undoingOnFailure` takes back the records).
    static func upNextExceptions(
        _ arguments: [String: JSONValue], in modelContext: NSManagedObjectContext,
        base: UpNextLedger, permission: UpNextAssistantPermission, now: Date = Date()
    ) throws -> String {
        // The key-value copy the ledger writes beside the records, put back if the save fails.
        let keyValue = base.forClass(of: modelContext)
        let ledger = keyValue.withRecords(in: modelContext)
        let keyValueBefore = keyValue.read(UpNextLedger.exceptionsKey)
        let call = ExceptionCall(
            arguments: arguments, context: modelContext, ledger: ledger, permission: permission, now: now
        )
        let action = arguments["action"]?.stringValue?.trimmed().lowercased() ?? "list"
        let reply: String
        switch action {
        case "list":
            MCPCallOutcome.markNothingWritten()
            return call.list()
        case "suggest":
            reply = try call.suggest()
        case "add":
            reply = try call.add()
        case "end", "off", "on", "remove":
            reply = try call.change(action)
        default:
            throw MCPToolError("action is list, suggest, add, end (or off), on or remove.")
        }
        guard !modelContext.hasChanges || modelContext.safeSave() else {
            if keyValue.read(UpNextLedger.exceptionsKey) != keyValueBefore {
                keyValue.write(UpNextLedger.exceptionsKey, keyValueBefore.isEmpty ? nil : keyValueBefore)
            }
            throw MCPToolError("The change could not be saved.")
        }
        return reply
    }

    /// One call of `up_next_exceptions`: its arguments and what it reads.
    struct ExceptionCall {
        let arguments: [String: JSONValue]
        let context: NSManagedObjectContext
        let ledger: UpNextLedger
        let permission: UpNextAssistantPermission
        let now: Date
        let calendar = AppCalendar.shared
        let today: Date
        private let names: [String: String]

        init(
            arguments: [String: JSONValue], context: NSManagedObjectContext, ledger: UpNextLedger,
            permission: UpNextAssistantPermission, now: Date
        ) {
            self.arguments = arguments
            self.context = context
            self.ledger = ledger
            self.permission = permission
            self.now = now
            today = AppCalendar.startOfDay(now)
            let all = DataQueryService(context: context).fetchAllStudents(excludeWithdrawn: false)
            names = Dictionary(
                all.compactMap { student in student.id.map { ($0.uuidString.uppercased(), student.shortName) } },
                uniquingKeysWith: { first, _ in first }
            )
        }

        func name(_ id: String) -> String { names[id.uppercased()] ?? "A child" }

        /// The teacher allowed the assistant to add special cases, or said yes to this one in the chat.
        var teacherSaidYes: Bool {
            permission >= .addSpecialCases || arguments["teacher_confirmed"]?.boolValue == true
        }

        /// Its sentence, the lesson or work it waits for, and its id.
        func words(_ exception: UpNextException) -> String {
            exception.sentence(names: name, today: today)
                + MCPNotebookTools.goalWords(exception, in: context) + " [id=\(exception.id)]"
        }

        // MARK: Suggest and add

        func suggest() throws -> String {
            let suggestion = try MCPNotebookTools.newException(arguments, today: today, in: context)
            if let same = ledger.suggestion(matching: suggestion) {
                MCPCallOutcome.markNothingWritten()
                return "Already suggested: \(words(same)) It still waits for the teacher's Add it in "
                    + "Settings › Up next; nothing new was saved."
            }
            ledger.saveSuggestion(suggestion)
            return "Suggested: \(words(suggestion)) "
                + "It waits for the teacher's Add it in Settings › Up next; it changes nothing until then."
        }

        func add() throws -> String {
            var exception = try MCPNotebookTools.newException(arguments, today: today, in: context)
            guard teacherSaidYes else {
                if let same = ledger.suggestion(matching: exception) {
                    MCPCallOutcome.markNothingWritten()
                    return "Already suggested, not a special case, because the teacher has the assistant set to "
                        + "only suggest: \(words(same)) If the teacher says yes to it in this chat, call add "
                        + "again with teacher_confirmed true."
                }
                ledger.saveSuggestion(exception)
                return "Saved as a suggestion, not a special case, because the teacher has the assistant set to "
                    + "only suggest: \(words(exception)) It waits for the teacher's Add it in Settings › Up next. "
                    + "If the teacher says yes to it in this chat, call add again with teacher_confirmed true; "
                    + "the suggestion then goes by itself."
            }
            // The teacher's yes takes the matching suggestion with it.
            let matching = ledger.suggestedExceptions.filter { $0.isSameCase(as: exception) }
            matching.forEach { ledger.removeSuggestion(id: $0.id) }
            let tookSuggestion = matching.isEmpty ? "" : " The matching suggestion is gone from the list."
            let live = ledger.exceptions.filter { !$0.hasEnded(before: today, calendar: calendar) }
            if let same = live.first(where: { $0.isSameCase(as: exception) }) {
                if matching.isEmpty { MCPCallOutcome.markNothingWritten() }
                return "Already a special case: \(words(same))" + tookSuggestion
            }
            exception.addedAt = now
            let overruled = live.filter { exception.clashes(with: $0) }
            ledger.saveException(exception)
            var reply = "Added: \(words(exception))" + tookSuggestion
            if !overruled.isEmpty {
                reply += " It overrules, being newer: "
                    + overruled.map { $0.sentence(names: name, today: today) }.joined(separator: " ")
            }
            return reply
        }

        // MARK: End, on and remove

        func change(_ action: String) throws -> String {
            let id = try MCPNotebookTools.requireString(arguments, "id")
            guard let exception = ledger.exceptions.first(where: { $0.id.caseInsensitiveCompare(id) == .orderedSame })
            else {
                guard let suggestion = ledger.suggestedExceptions.first(where: {
                    $0.id.caseInsensitiveCompare(id) == .orderedSame
                }) else {
                    throw MCPToolError("No special case or suggestion has that id. List them first.")
                }
                guard action == "remove" else {
                    throw MCPToolError("That id is a suggestion, which isn't in force yet. Remove it instead.")
                }
                // Its own suggestion: the assistant may always take it back.
                ledger.removeSuggestion(id: suggestion.id)
                return "Removed the suggestion: \(suggestion.sentence(names: name, today: today))"
            }
            switch action {
            case "end", "off":
                try requireYes(for: exception, doing: "end")
                var ended = exception
                let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
                ended.endedOn = UpNextLedger.dayString(yesterday)
                ledger.saveException(ended)
                return "Ended: \(ended.sentence(names: name, today: today))"
            case "on":
                guard exception.hasEnded(before: today, calendar: calendar) else {
                    throw MCPToolError("That one is already on.")
                }
                try requireYes(for: exception, doing: "on")
                guard let back = exception.turnedBackOn(today: today) else {
                    throw MCPToolError(
                        "Its day has passed, so it can't simply go back on. Add it again with the day it's for."
                    )
                }
                ledger.saveException(back)
                return "Turned back on: \(words(back))"
            default:
                try requireYes(for: exception, doing: "remove")
                ledger.removeException(id: exception.id)
                return "Removed: \(exception.sentence(names: name, today: today))"
            }
        }

        /// Turning one back on, and ending or removing one the teacher
        /// added, need the teacher's permission or a yes in the chat.
        private func requireYes(for exception: UpNextException, doing action: String) throws {
            guard !teacherSaidYes else { return }
            if action == "on" {
                throw MCPToolError(
                    "Turning a special case back on needs the teacher's yes. Ask in this chat; if the teacher says "
                        + "yes, call on again with teacher_confirmed true."
                )
            }
            guard !exception.isFromAssistant else { return }
            throw MCPToolError(
                "The teacher added this special case, so the assistant can't \(action) it on its own. Ask in this "
                    + "chat; if the teacher says yes, call \(action) again with teacher_confirmed true."
            )
        }

        // MARK: List

        /// Each special case with who added it, whether it is on, ended or
        /// overruled, how long or why it ended, what it waits for and its
        /// id, then the suggestions.
        func list() -> String {
            let shown = ledger.exceptions.filter { !$0.isLetGo(on: today, calendar: calendar) }
            let overruled = UpNextException.overruled(shown.filter { !$0.hasEnded(before: today, calendar: calendar) })
            let lines = shown.map { exception -> String in
                let author = exception.isFromAssistant ? "added by your assistant" : "added by you"
                let state = exception.hasEnded(before: today, calendar: calendar) ? "ended"
                    : overruled[exception.id].map { "overruled by a newer one [id=\($0)]" } ?? "on"
                return "\(words(exception)) (\(author); \(state))"
            }
            let pairs = ledger.pairs.map {
                "\(name($0.first)) and \(name($0.second)): \($0.kind.title.lowercased()) (set before special cases)."
            }
            let suggestions = ledger.suggestedExceptions.map {
                "\(words($0)) (suggested by your assistant; waits for the teacher's Add it)"
            }
            let all = lines + pairs
            var text = all.isEmpty ? "No special cases." : all.joined(separator: "\n")
            if !suggestions.isEmpty { text += "\n\nSuggestions waiting:\n" + suggestions.joined(separator: "\n") }
            return text
        }
    }
}
