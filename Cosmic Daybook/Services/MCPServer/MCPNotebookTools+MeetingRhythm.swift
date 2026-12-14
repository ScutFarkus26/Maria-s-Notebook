// MCPNotebookTools+MeetingRhythm.swift
// The meeting rhythm over MCP (plan "Meeting rhythm and work chart"):
// student_record's rhythm line (profile and meetings) and update_student's
// meeting_rhythm values. The rule is `MeetingRhythm`, the one the roster,
// Today and the Meetings queue read.

import CoreData
import Foundation

extension MCPNotebookTools {

    /// update_student's `meeting_rhythm` argument.
    static let meetingRhythmProperty: JSONValue = [
        "type": "string",
        "enum": ["default", "every_day", "1_week", "2_weeks", "3_weeks", "4_weeks", "off"],
        "description": .string("How often the guide meets her: \"default\" (the class's, set in Settings › Up "
            + "next › Meetings: every 2 weeks unless changed, every week while she is new), every day, every "
            + "1-4 weeks, or \"off\" (never due). student_record says whether she is due")
    ]

    /// Her meeting rhythm, her last held meeting and whether she is due
    /// (`MeetingRhythm`), on one line: "Meetings: every 2 weeks (the default);
    /// last held 2026-11-20, 8 school days ago; due for a meeting."
    static func meetingRhythmLine(
        for student: CDStudent, now: Date = Date(), in modelContext: NSManagedObjectContext
    ) -> String {
        let choice = MeetingRhythm.choice(for: student)
        let isNew = MeetingRhythm.isNew(student, now: now)
        guard let id = student.id,
              let status = MeetingRhythm.statuses(for: [student], now: now, in: modelContext)[id]
        else { return "Meetings: no record." }
        let rhythm: String
        switch choice {
        case .off: return "Meetings: off (she is never due)."
        case .standard:
            let days = MeetingRhythm.defaultDays(isNew: isNew)
            rhythm = MeetingRhythm.words(schoolDays: days, capitalized: false)
                + (days != MeetingSettings.classDays ? " (the default for a new child)" : " (the default)")
        case .everyDay, .weeks:
            rhythm = choice.title.lowercased()
        }
        var parts = ["Meetings: \(rhythm)"]
        if let lastHeld = status.lastHeld, let days = status.schoolDaysSince {
            let ago = days == 0 ? "today" : days == 1 ? "1 school day ago" : "\(days) school days ago"
            parts.append("last held \(dayString(lastHeld)), \(ago)")
        } else if let lastHeld = status.lastHeld {
            parts.append("last held \(dayString(lastHeld)), before this school year")
        } else {
            parts.append("no meeting held yet")
        }
        parts.append(status.isDue ? "due for a meeting" : "not due")
        return parts.joined(separator: "; ") + "."
    }

    /// update_student's `meeting_rhythm`, nil when it wasn't passed.
    static func meetingRhythmArgument(_ arguments: [String: JSONValue]) throws -> MeetingRhythmChoice? {
        guard let text = arguments["meeting_rhythm"]?.stringValue?.trimmed(), !text.isEmpty else { return nil }
        return try meetingRhythmChoice(text)
    }

    /// "default", "every_day", "1_week"…"4_weeks" or "off" (also "1 week", "2 weeks").
    static func meetingRhythmChoice(_ text: String) throws -> MeetingRhythmChoice {
        let key = text.lowercased().replacingOccurrences(of: " ", with: "_")
        switch key {
        case "default": return .standard
        case "off": return .off
        case "every_day", "daily", "1_day": return .everyDay
        default:
            let digits = key.prefix { $0.isNumber }
            if let weeks = Int(digits), (1...4).contains(weeks),
               key.dropFirst(digits.count).hasPrefix("_week") {
                return .weeks(weeks)
            }
            throw MCPToolError(
                "meeting_rhythm must be \"default\", \"every_day\", \"1_week\", \"2_weeks\", \"3_weeks\", \"4_weeks\" or \"off\"."
            )
        }
    }
}
