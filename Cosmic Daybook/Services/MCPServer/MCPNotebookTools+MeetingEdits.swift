//
//  MCPNotebookTools+MeetingEdits.swift
//  Cosmic Daybook
//
//  Editing a saved meeting: the app's Edit Meeting form (`MeetingEditForm`)
//  over MCP. Both write through `MeetingEdit`, so an edit lands the same way
//  from either. Only the record changes — its booking, goals (focus items)
//  and work reviews are left alone.
//

import CoreData
import Foundation

extension MCPNotebookTools {

    static func updateMeetingEntryTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "update_meeting_entry",
            title: "Edit Student Meeting",
            description: "Edit a saved student meeting by its id (create_meeting_entry returns it, and "
                + "student_record section meetings lists it beside each meeting): its day, whether it "
                + "was completed, the reflection, focus, lesson requests or guide notes. Only the "
                + "fields given change, and each replaces what is there; an empty string clears one. "
                + "focus is the meeting's written summary of what she was working toward: changing it "
                + "doesn't add or close goals (add_follow_up and resolve_follow_up do that). The "
                + "meeting's booking is not touched.",
            inputSchema: updateMeetingEntrySchema,
            annotations: .idempotentWrite,
            handler: { arguments in
                try undoingOnFailure(context()) { try updateMeetingEntry(arguments: arguments, in: $0) }
            }
        )
    }

    private static let updateMeetingEntrySchema: JSONValue = [
        "type": "object",
        "properties": [
            "meeting_id": [
                "type": "string",
                "description": "The meeting's id, from create_meeting_entry or student_record (meetings)"
            ],
            "date": [
                "type": "string",
                "description": "The day it was held, YYYY-MM-DD; not a day still to come"
            ],
            "completed": [
                "type": "boolean",
                "description": "Whether the meeting was completed"
            ],
            "reflection": [
                "type": "string",
                "description": "Replacement reflection: how the work is going, in her words or yours"
            ],
            "focus": [
                "type": "string",
                "description": "Replacement focus summary (the goals themselves are unchanged)"
            ],
            "lesson_requests": [
                "type": "string",
                "description": "Replacement lesson requests"
            ],
            "guide_notes": [
                "type": "string",
                "description": "Replacement private guide notes"
            ]
        ],
        "required": ["meeting_id"]
    ]

    static func updateMeetingEntry(
        arguments: [String: JSONValue], in modelContext: NSManagedObjectContext
    ) throws -> String {
        let idString = try requireString(arguments, "meeting_id")
        guard let meetingID = UUID(uuidString: idString) else {
            throw MCPToolError("meeting_id must be a meeting id from create_meeting_entry or student_record.")
        }
        // Everything is read and checked before the meeting is touched.
        let textKeys = ["reflection", "focus", "lesson_requests", "guide_notes"]
        let givenTexts = textKeys.filter { arguments[$0]?.stringValue != nil }
        let completed = arguments["completed"]?.boolValue
        let hasDate = arguments["date"]?.stringValue.map { !$0.trimmed().isEmpty } ?? false
        guard hasDate || completed != nil || !givenTexts.isEmpty else {
            throw MCPToolError(
                "update_meeting_entry refused — nothing has been changed. Give at least one of date, "
                    + "completed, reflection, focus, lesson_requests or guide_notes."
            )
        }
        let date: Date? = hasDate ? try heldMeetingDay(arguments, tool: "update_meeting_entry") : nil
        guard let meeting = modelContext.object(CDStudentMeeting.self, id: meetingID) else {
            throw MCPToolError("No meeting has the id \(idString). student_record (meetings) lists each one's id.")
        }

        var edit = MeetingEdit(meeting)
        if let date { edit.date = date }
        if let completed { edit.completed = completed }
        replaceTexts(of: &edit, from: arguments)

        let changed = edit.apply(to: meeting)
        let who = meeting.studentIDUUID
            .flatMap { modelContext.object(CDStudent.self, id: $0) }
            .map(\.fullName) ?? "a student"
        let label = "[meeting id=\(meetingID.uuidString)] with \(who), \(dayString(meeting.date))"
        guard !changed.isEmpty else {
            return "Nothing to change: the meeting \(label) already reads that way."
        }
        guard modelContext.safeSave() else {
            throw MCPToolError("The meeting could not be saved.")
        }
        let names = changed.map(\.rawValue).joined(separator: ", ")
        return "Updated the meeting \(label): \(names)."
    }

    /// The text fields given, each replacing the meeting's own ("" clears it).
    private static func replaceTexts(of edit: inout MeetingEdit, from arguments: [String: JSONValue]) {
        if let text = arguments["reflection"]?.stringValue { edit.reflection = text }
        if let text = arguments["focus"]?.stringValue { edit.focus = text }
        if let text = arguments["lesson_requests"]?.stringValue { edit.requests = text }
        if let text = arguments["guide_notes"]?.stringValue { edit.guideNotes = text }
    }
}
