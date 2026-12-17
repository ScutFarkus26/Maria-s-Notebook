//
//  MCPNotebookTools+RunningList.swift
//  Cosmic Daybook
//
//  Up next as a running list over MCP (plan "Up next running list", step
//  6): `set_day_times` (a day's start and clean-up, or the usual ones),
//  `arrange_up_next` (order, pins and lesson lengths) and `notes_for_claude`
//  (add, remove, list). Each writes the same Up next marks the app's page
//  and Settings write; `up_next` reads the list with its times.
//

import CoreData
import Foundation

extension MCPNotebookTools {

    static func runningListTools(context: @escaping MCPContextProvider) -> [MCPToolDefinition] {
        [setDayTimesTool(context: context), arrangeUpNextTool(context: context), notesForClaudeTool(context: context)]
    }

    /// The running list as the app shows it, read without the morning write.
    static func runningList(in modelContext: NSManagedObjectContext) -> UpNextRunningList {
        let model = UpNextTodayModel()
        model.writesPicks = false
        model.refresh(context: modelContext)
        return UpNextRunningListBuilder.build(from: model, context: modelContext)
    }

    /// The running list's lines for `up_next`.
    static func describeRunningList(in modelContext: NSManagedObjectContext) -> [String] {
        let list = runningList(in: modelContext)
        let ledger = UpNextLedger.synced.withRecords(in: modelContext)
        var lines: [String] = []
        if !list.rows.isEmpty {
            lines.append("Running list, in order (~ is an estimate; times move by themselves):")
            for (index, row) in list.rows.enumerated() {
                if index == list.firstDayEndsBefore { lines.append("-- today probably ends here --") }
                let day = row.timed.dayIndex.flatMap { list.days.indices.contains($0) ? list.days[$0].day : nil }
                let when = day.map { "\(weekdayName($0)) \(UpNextRunningWords.time(of: row.timed))" } ?? "later"
                var tags = ["\(row.length) min"]
                if row.isPinned { tags.append("pinned") }
                if row.isGiven { tags.append("given") }
                if row.isStarted { tags.append("started") }
                let tagText = tags.joined(separator: ", ")
                lines.append("\(index + 1). \(when) \(row.lessonName) — \(row.childNames) (\(tagText))")
            }
            if list.firstDayEndsBefore == list.rows.count { lines.append("-- today probably ends here --") }
        }
        let times = ledger.dayTimes(on: Date())
        lines.append("Today runs \(UpNextRunningWords.time(times.start))–\(UpNextRunningWords.time(times.cleanUp))"
            + " (clean-up); lessons last \(ledger.standardLength) minutes unless set.")
        let notes = ledger.notesForClaude
        lines.append(notes.isEmpty ? "No notes for Claude." : "Notes for Claude:")
        lines += notes.map { noteLine($0) }
        return lines
    }

    private static func noteLine(_ note: UpNextNote) -> String {
        let ends = note.ends.map { " (ends \(dayString($0)))" } ?? ""
        return "- \(note.text)\(ends) [note id=\(note.id)]"
    }

    // MARK: - set_day_times

    static func setDayTimesTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "set_day_times",
            title: "Set Day Times",
            description: "When lessons can start and when clean-up begins (Up next starts every lesson before it), for one "
                + "day (\"start at 9 today\", \"clean up at 2:30, science day\") or, with usual, every day. "
                + "Times like 9:00 or 2:30 (1:00 to 6:59 read as afternoon). reset puts a day back to the usual "
                + "times. Up next's times move by themselves.",
            inputSchema: [
                "type": "object",
                "properties": [
                    "date": ["type": "string", "description": "YYYY-MM-DD; default today"],
                    "start": ["type": "string", "description": "When lessons can start, e.g. 9:00"],
                    "clean_up": ["type": "string", "description": "When clean-up begins, e.g. 3:15"],
                    "usual": ["type": "boolean", "description": "Change the usual times instead of one day's"],
                    "reset": ["type": "boolean", "description": "Put the day back to the usual times"]
                ]
            ],
            annotations: .idempotentWrite,
            handler: { arguments in try setDayTimes(arguments, in: context()) }
        )
    }

    private static func setDayTimes(
        _ arguments: [String: JSONValue], in modelContext: NSManagedObjectContext
    ) throws -> String {
        let ledger = UpNextLedger.synced.withRecords(in: modelContext)
        let today = AppCalendar.startOfDay(Date())
        let day = try dayArgument(arguments, "date").map(AppCalendar.startOfDay) ?? today
        if arguments["reset"]?.boolValue == true {
            ledger.setDayTimes(nil, on: day, today: today)
            try saveRunningList(modelContext)
            return "\(dayString(day)) is back to the usual times."
        }
        let usual = arguments["usual"]?.boolValue == true
        var times = usual ? ledger.standardDayTimes : ledger.dayTimes(on: day)
        if let text = arguments["start"]?.stringValue { times.start = try minute(from: text) }
        if let text = arguments["clean_up"]?.stringValue { times.cleanUp = try minute(from: text) }
        guard times.start < times.cleanUp else {
            throw MCPToolError("The start has to come before clean-up.")
        }
        if usual {
            ledger.setStandardDayTimes(times)
        } else {
            guard day >= today else { throw MCPToolError("Pick today or a day ahead.") }
            ledger.setDayTimes(times, on: day, today: today)
        }
        try saveRunningList(modelContext)
        let span = "\(UpNextRunningWords.time(times.start))–\(UpNextRunningWords.time(times.cleanUp))"
        return usual ? "Every day now runs \(span)." : "\(dayString(day)) runs \(span)."
    }

    /// "9", "9:00", "2:30", "14:30" → minutes after midnight; 1 to 6 o'clock is afternoon.
    static func minute(from text: String) throws -> Int {
        let parts = text.lowercased().replacingOccurrences(of: "pm", with: "")
            .replacingOccurrences(of: "am", with: "").trimmingCharacters(in: .whitespaces)
            .split(separator: ":").map { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard let hourValue = parts.first ?? nil, (0...23).contains(hourValue), parts.count <= 2 else {
            throw MCPToolError("\"\(text)\" isn't a time. Write it like 9:00 or 2:30.")
        }
        let minutes = parts.count == 2 ? (parts[1] ?? -1) : 0
        guard (0...59).contains(minutes) else { throw MCPToolError("\"\(text)\" isn't a time. Write it like 9:00.") }
        let hour = (1...6).contains(hourValue) ? hourValue + 12 : hourValue
        return hour * 60 + minutes
    }

    private static func saveRunningList(_ modelContext: NSManagedObjectContext) throws {
        guard modelContext.hasChanges else { return }
        do {
            try modelContext.save()
        } catch {
            throw MCPToolError("Couldn't save the change. Try again.")
        }
    }

    // MARK: - arrange_up_next

    static func arrangeUpNextTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        let lessonList: JSONValue = [
            "type": "array", "items": ["type": "string"],
            "description": "Lesson names or ids, as up_next lists them"
        ]
        return MCPToolDefinition(
            name: "arrange_up_next",
            title: "Arrange Up Next",
            description: "Change Up next's running list: order puts these lessons first, in this order, and "
                + "the rest keep theirs after them (a pinned lesson keeps its place); pin or unpin lessons; "
                + "set how long a lesson takes (lengths, minutes 5 to 180; 0 for the usual). Use it after "
                + "the guide adds a note for Claude and each morning. Times move by themselves.",
            inputSchema: [
                "type": "object",
                "properties": [
                    "order": lessonList,
                    "pin": lessonList,
                    "unpin": lessonList,
                    "lengths": [
                        "type": "array",
                        "items": [
                            "type": "object",
                            "properties": [
                                "lesson": ["type": "string"], "minutes": ["type": "integer"]
                            ],
                            "required": ["lesson", "minutes"]
                        ],
                        "description": "How long lessons take"
                    ],
                    "confirm": [
                        "type": "boolean",
                        "description": .string("Only after the guide says yes: pin even when it gives a "
                            + "child two lessons in one half of the day")
                    ]
                ]
            ],
            annotations: .idempotentWrite,
            handler: { arguments in try arrangeUpNext(arguments, in: context()) }
        )
    }

    private static func arrangeUpNext(
        _ arguments: [String: JSONValue], in modelContext: NSManagedObjectContext
    ) throws -> String {
        let ledger = UpNextLedger.synced.withRecords(in: modelContext)
        var done: [String] = []
        let list = runningList(in: modelContext)
        let tokens = list.rows.map(\.token)
        let pinnedBefore = ledger.pins
        var pinned: [UpNextToken] = []
        for (key, isOn) in [("pin", true), ("unpin", false)] {
            for reference in stringArrayArgument(arguments, key) {
                let token = try row(reference, in: tokens, list: list, context: modelContext)
                ledger.setPinned(isOn, token)
                if isOn && !pinnedBefore.contains(token) { pinned.append(token) }
                done.append("\(isOn ? "Pinned" : "Unpinned") \(name(of: token, in: list))")
            }
        }
        try confirmPins(pinned, ledger: ledger, arguments: arguments, in: modelContext)
        // Lengths after the pins' check, so a refused pin leaves them as they were.
        for entry in arguments["lengths"]?.arrayValue ?? [] {
            guard let object = entry.objectValue, let reference = object["lesson"]?.stringValue,
                  let minutes = object["minutes"]?.intValue else { continue }
            let lesson = try resolveLessonReference(reference, in: modelContext)
            guard let id = lesson.id?.uuidString else { continue }
            ledger.setLength(minutes > 0 ? UpNextLedger.clampLength(minutes) : nil, lessonID: id)
            done.append(minutes > 0 ? "\(lesson.name) takes \(UpNextLedger.clampLength(minutes)) minutes"
                : "\(lesson.name) takes the usual time")
        }
        let order = stringArrayArgument(arguments, "order")
        if !order.isEmpty {
            let requested = try order.map { try row($0, in: tokens, list: list, context: modelContext) }
            ledger.setListOrder(UpNextListOrder.reorder(tokens, requested: requested, pins: ledger.pins))
            done.append("Put first: \(requested.map { name(of: $0, in: list) }.joined(separator: ", "))")
        }
        guard !done.isEmpty else { throw MCPToolError("Pass order, pin, unpin or lengths.") }
        try saveRunningList(modelContext)
        return (done + [""] + describeRunningList(in: modelContext)).joined(separator: "\n")
    }

    /// A pin that keeps a child's second lesson in one half day needs
    /// Danny's yes: without `confirm`, nothing is saved and the question
    /// goes back for Claude to ask him.
    private static func confirmPins(
        _ pinned: [UpNextToken], ledger: UpNextLedger, arguments: [String: JSONValue],
        in modelContext: NSManagedObjectContext
    ) throws {
        guard !pinned.isEmpty, arguments["confirm"]?.boolValue != true,
              UpNextSettingsStore.current.warnTwoInHalf else { return }
        let after = runningList(in: modelContext)
        let questions = pinned.compactMap { UpNextHalfDayCheck.question(for: $0, in: after) }
        guard !questions.isEmpty else { return }
        // The pins went to synced storage too: take them back through the
        // ledger, not just the context.
        for token in pinned { ledger.setPinned(false, token) }
        modelContext.rollback()
        throw MCPToolError(
            questions.joined(separator: " ") + " Nothing was changed. Ask the teacher; if they say yes, "
                + "call arrange_up_next again with confirm: true."
        )
    }

    /// The list's row for a lesson name or id: the first one for that lesson.
    private static func row(
        _ reference: String, in tokens: [UpNextToken], list: UpNextRunningList, context: NSManagedObjectContext
    ) throws -> UpNextToken {
        let lesson = try resolveLessonReference(reference, in: context)
        guard let id = lesson.id?.uuidString,
              let token = tokens.first(where: { $0.lessonID.caseInsensitiveCompare(id) == .orderedSame }) else {
            throw MCPToolError("\(lesson.name) isn't on Up next's list. Read up_next for what is.")
        }
        return token
    }

    private static func name(of token: UpNextToken, in list: UpNextRunningList) -> String {
        list.rows.first { $0.token == token }?.lessonName ?? "the lesson"
    }

    // MARK: - notes_for_claude

    static func notesForClaudeTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "notes_for_claude",
            title: "Notes for Claude",
            description: "The guide's notes for arranging Up next (\"Dalia should finish Geometry in two weeks\"), "
                + "shown in full on the Up next page and in Settings › Up next. add saves one (with an optional "
                + "end date), remove deletes one by its note id, list reads them. After adding one, rearrange "
                + "the list with arrange_up_next.",
            inputSchema: [
                "type": "object",
                "properties": [
                    "action": ["type": "string", "enum": ["add", "remove", "list"]],
                    "text": ["type": "string", "description": "For add: the note, in the guide's words"],
                    "ends": ["type": "string", "description": "For add: YYYY-MM-DD it stops applying, if any"],
                    "note_id": ["type": "string", "description": "For remove"]
                ],
                "required": ["action"]
            ],
            annotations: .write,
            handler: { arguments in try notesForClaude(arguments, in: context()) }
        )
    }

    private static func notesForClaude(
        _ arguments: [String: JSONValue], in modelContext: NSManagedObjectContext
    ) throws -> String {
        let ledger = UpNextLedger.synced.withRecords(in: modelContext)
        switch try requireString(arguments, "action") {
        case "add":
            let text = try requireString(arguments, "text").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { throw MCPToolError("Write the note in text.") }
            let note = UpNextNote(added: Date(), ends: try dayArgument(arguments, "ends"), text: text)
            ledger.addNote(note)
            try saveRunningList(modelContext)
            return "Saved: \(noteLine(note).dropFirst(2))"
        case "remove":
            let id = try requireString(arguments, "note_id")
            guard ledger.removeNote(id: id) else { throw MCPToolError("There's no note with that id.") }
            try saveRunningList(modelContext)
            return "Deleted the note."
        case "list":
            let notes = ledger.notesForClaude
            return notes.isEmpty ? "No notes for Claude." : notes.map { noteLine($0) }.joined(separator: "\n")
        default:
            throw MCPToolError("action is add, remove or list.")
        }
    }
}
