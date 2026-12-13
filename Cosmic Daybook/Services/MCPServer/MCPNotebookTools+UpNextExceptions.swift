//
//  MCPNotebookTools+UpNextExceptions.swift
//  Cosmic Daybook
//
//  `up_next_exceptions` (plan "Up next rules in Settings", step 3): the
//  Exceptions page of Settings › Up next for Claude. List them, add one
//  (marked "from your note" on the page), turn one off, turn it back on, or
//  remove it. Written through the same ledger the page writes
//  (`UpNextLedger+Exceptions`).
//

import CoreData
import Foundation

extension MCPNotebookTools {

    static func upNextExceptionsTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "up_next_exceptions",
            title: "Up Next Exceptions",
            description: "Danny's Up next exceptions: special cases that beat Up next's rules until they end. "
                + "Kinds: unavailable (a child isn't available on a weekday or a date, morning, afternoon or all "
                + "day), keep_apart and keep_with (two children), two_in_half (a child may have two lessons in "
                + "one half day), pause_subject (a subject paused for a child). How long: one_day (give date), "
                + "every_week (give weekday for unavailable or two_in_half; ongoing until turned off), "
                + "until_date (give until). action list (the default) shows them with their ids; add needs "
                + "kind and students; off ends one today; on turns an ended one back on; remove deletes it. "
                + "Exceptions added here show \"from your note\" in the app.",
            inputSchema: [
                "type": "object",
                "properties": [
                    "action": ["type": "string", "enum": ["list", "add", "off", "on", "remove"]],
                    "kind": [
                        "type": "string",
                        "enum": ["unavailable", "keep_apart", "keep_with", "two_in_half", "pause_subject"]
                    ],
                    "students": [
                        "type": "array", "items": ["type": "string"],
                        "description": "One child's name, or two for keep_apart and keep_with"
                    ],
                    "how_long": ["type": "string", "enum": ["one_day", "every_week", "until_date"]],
                    "weekday": ["type": "string", "description": "Monday … Friday, for every_week or until_date"],
                    "date": ["type": "string", "description": "YYYY-MM-DD, for one_day"],
                    "until": ["type": "string", "description": "YYYY-MM-DD, the last day, for until_date"],
                    "part": ["type": "string", "enum": ["all_day", "morning", "afternoon"]],
                    "subject": [
                        "type": "string", "enum": .array(UpNextSubject.allCases.map { .string($0.rawValue) }),
                        "description": "For pause_subject"
                    ],
                    "note": ["type": "string", "description": "A few words of why, such as \"dentist\""],
                    "id": ["type": "string", "description": "The exception's id, for off, on and remove"]
                ]
            ],
            annotations: .write,
            handler: { arguments in try upNextExceptions(arguments, in: context()) }
        )
    }

    private static func upNextExceptions(
        _ arguments: [String: JSONValue], in modelContext: NSManagedObjectContext
    ) throws -> String {
        let ledger = UpNextLedger.synced.withRecords(in: modelContext)
        let today = AppCalendar.startOfDay(Date())
        let all = DataQueryService(context: modelContext).fetchAllStudents(excludeWithdrawn: false)
        let names = Dictionary(
            all.compactMap { student in student.id.map { ($0.uuidString.uppercased(), student.shortName) } },
            uniquingKeysWith: { first, _ in first }
        )
        let name = { (id: String) in names[id.uppercased()] ?? "A child" }
        let action = arguments["action"]?.stringValue ?? "list"
        var reply: String
        switch action {
        case "list":
            let shown = ledger.exceptions.filter { !$0.isLetGo(on: today, calendar: AppCalendar.shared) }
            let pairs = ledger.pairs.map {
                "\(name($0.first)) and \(name($0.second)): \($0.kind.title.lowercased()) (set before exceptions)."
            }
            let lines = shown.map { "\($0.sentence(names: name, today: today)) [id=\($0.id)]" } + pairs
            return lines.isEmpty ? "No exceptions." : lines.joined(separator: "\n")
        case "add":
            let exception = try newException(arguments, today: today, in: modelContext)
            ledger.saveException(exception)
            reply = "Added: \(exception.sentence(names: name, today: today))"
        case "off", "on", "remove":
            let id = try requireString(arguments, "id")
            guard var exception = ledger.exceptions.first(where: { $0.id.caseInsensitiveCompare(id) == .orderedSame })
            else { throw MCPToolError("No exception has that id. List them first.") }
            switch action {
            case "off":
                let yesterday = AppCalendar.shared.date(byAdding: .day, value: -1, to: today) ?? today
                exception.endedOn = UpNextLedger.dayString(yesterday)
                ledger.saveException(exception)
                reply = "Turned off: \(exception.sentence(names: name, today: today))"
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
            throw MCPToolError("action is list, add, off, on or remove.")
        }
        guard !modelContext.hasChanges || modelContext.safeSave() else {
            throw MCPToolError("The change could not be saved.")
        }
        return reply
    }

    private static func newException(
        _ arguments: [String: JSONValue], today: Date, in modelContext: NSManagedObjectContext
    ) throws -> UpNextException {
        let kinds: [String: UpNextException.Kind] = [
            "unavailable": .unavailable, "keep_apart": .keepApart, "keep_with": .keepWith,
            "two_in_half": .twoInHalf, "pause_subject": .pauseSubject
        ]
        guard let kind = arguments["kind"]?.stringValue.flatMap({ kinds[$0] }) else {
            throw MCPToolError("Say which kind: unavailable, keep_apart, keep_with, two_in_half or pause_subject.")
        }
        let students = try stringArrayArgument(arguments, "students").map {
            try resolveStudent(named: $0, in: modelContext)
        }
        let ids = students.compactMap { $0.id?.uuidString }
        var exception = UpNextException(kind: kind, children: ids)
        exception.fromNote = true
        if let note = arguments["note"]?.stringValue?.trimmed(), !note.isEmpty { exception.note = note }
        let spans: [String: UpNextException.Span] = [
            "one_day": .oneDay, "every_week": .everyWeek, "until_date": .untilDate
        ]
        exception.span = arguments["how_long"]?.stringValue.flatMap { spans[$0] } ?? .everyWeek
        let parts: [String: UpNextException.Part] = ["all_day": .allDay, "morning": .morning, "afternoon": .afternoon]
        exception.part = arguments["part"]?.stringValue.flatMap { parts[$0] } ?? .allDay
        if let weekday = arguments["weekday"]?.stringValue?.trimmed().lowercased(), !weekday.isEmpty {
            let index = (1...7).first {
                UpNextException.weekdayName($0).lowercased().hasPrefix(String(weekday.prefix(3)))
            }
            guard let index else { throw MCPToolError("weekday is a day of the week, such as Wednesday.") }
            exception.weekday = index
        }
        if let date = try dayArgument(arguments, "date") { exception.day = UpNextLedger.dayString(date) }
        if let until = try dayArgument(arguments, "until") { exception.until = UpNextLedger.dayString(until) }
        if exception.span == .oneDay, exception.day == nil { exception.day = UpNextLedger.dayString(today) }
        exception.subject = arguments["subject"]?.stringValue.flatMap(UpNextSubject.init(rawValue:))
        guard exception.isComplete else {
            throw MCPToolError(
                kind.isPair ? "Give exactly two different children."
                    : kind == .pauseSubject ? "Give one child and the subject to pause."
                    : exception.span == .untilDate ? "Give the last day as until (YYYY-MM-DD)." : "Give one child."
            )
        }
        return exception
    }
}
