//
//  MCPNotebookTools+Writes.swift
//  Cosmic Daybook
//
//  Write tools. Observation capture follows the same sanctioned path as
//  LogObservationIntent and QuickNoteViewModel: build the CDNote, set its
//  scope, sync student links, and save through safeSave so CloudKit
//  mirroring sees the change. Edits go through the same repositories the
//  in-app forms use (StudentRepository / NoteRepository). MCP clients
//  (Claude Desktop) show the teacher each tool call for approval before
//  it runs.
//

import CoreData
import Foundation

extension MCPNotebookTools {
    static func createObservationTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "create_observation",
            title: "Record Observation",
            description: "Record a new observation note about one or more students. Pass a notes array to file "
                + "several in one call, each with the same fields. An observation identical to one "
                + "already filed that day is reported rather than duplicated, unless force is true.",
            inputSchema: createObservationSchema,
            annotations: .write,
            handler: { arguments in
                try undoingOnFailure(context()) { try recordObservation(arguments: arguments, in: $0) }
            }
        )
    }

    /// Both forms of the tool. `notes` resolves every item before writing any
    /// of them (MCPNotebookTools+ObservationBatch); without it the arguments
    /// are one observation, as they always were.
    private static func recordObservation(
        arguments: [String: JSONValue], in modelContext: NSManagedObjectContext
    ) throws -> String {
        let force = arguments["force"]?.boolValue ?? false
        if let entries = arguments["notes"]?.arrayValue {
            let drafts = try observationDrafts(fromBatch: entries, in: modelContext)
            return try recordObservationBatch(drafts, force: force, in: modelContext)
        }

        let draft = try observationDraft(from: arguments, in: modelContext)
        if !force, let existing = existingObservation(
            body: draft.body, scope: draft.scope, on: draft.date, in: modelContext
        ) {
            return duplicateNotice(
                subject: "observation",
                citation: "[note id=\(citationID(existing.id))]",
                on: draft.date
            )
        }

        let note = insertObservation(draft, in: modelContext)
        guard modelContext.safeSave() else {
            throw MCPToolError("The observation could not be saved.")
        }
        announceSavedNote(note.id)
        return "Recorded observation [note id=\(citationID(note.id))] about \(draft.names) "
            + "on \(dayString(draft.date))."
    }

    // MARK: - Update Student

    static func updateStudentTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "update_student",
            title: "Update Student",
            description: "Edit a student's profile: nickname, first or last name, birthday, level, whether "
                + "they were born after sunset, their meeting rhythm, or their enrollment (a child leaving the "
                + "class, with their last day, or coming back). Only the fields provided are changed. A child "
                + "leaving comes off lessons and year-plan entries after their last day and out of the schedule's "
                + "groups from the day after it; once that day has passed, their own open work closes as "
                + "Incomplete. A child coming back gets back the year-plan entries leaving skipped.",
            inputSchema: [
                "type": "object",
                "properties": [
                    "student": [
                        "type": "string",
                        "description": "The student to edit: a name or nickname, or a student id from list_students"
                    ],
                    "nickname": [
                        "type": "string",
                        "description": "New nickname; pass an empty string to clear it"
                    ],
                    "first_name": ["type": "string", "description": "New first name"],
                    "last_name": ["type": "string", "description": "New last name"],
                    "birthday": ["type": "string", "description": "New birthday as YYYY-MM-DD"],
                    "level": ["type": "string", "description": "New level: \"lower\", \"upper\", or \"adolescent\""],
                    "born_after_sunset": [
                        "type": "boolean",
                        "description": .string("Whether the child was born after sunset. A Hebrew date begins "
                            + "at sunset, so true moves their Hebrew birthday to the next day's date; "
                            + "false moves it back")
                    ],
                    "meeting_rhythm": meetingRhythmProperty,
                    "enrollment": [
                        "type": "string",
                        "description": "\"enrolled\", \"withdrawn\" or \"transferred\""
                    ],
                    "last_day": [
                        "type": "string",
                        "description": .string("A leaving child's last day in class as YYYY-MM-DD (inclusive). "
                            + "Defaults to today when a child leaves without one")
                    ]
                ],
                "required": ["student"]
            ],
            annotations: .idempotentWrite,
            handler: { arguments in
                try undoingOnFailure(context()) { try updateStudent(arguments: arguments, in: $0) }
            }
        )
    }

    private static func updateStudent(
        arguments: [String: JSONValue], in modelContext: NSManagedObjectContext
    ) throws -> String {
        let reference = try requireString(arguments, "student")
        let student = try resolveStudentReference(reference, in: modelContext)
        guard let studentID = student.id else {
            throw MCPToolError("That student record has no identifier.")
        }

        let edits = try parseStudentEdits(from: arguments)
        let enrollment = try parseEnrollment(from: arguments, for: student)
        guard !edits.descriptions.isEmpty || enrollment != nil else {
            throw MCPToolError(
                "No changes were provided. Pass nickname, first_name, last_name, birthday, level, "
                    + "born_after_sunset, meeting_rhythm, enrollment or last_day."
            )
        }

        let repository = StudentRepository(context: modelContext)
        guard repository.updateStudent(
            id: studentID,
            firstName: edits.firstName,
            lastName: edits.lastName,
            birthday: edits.birthday,
            nickname: edits.nickname,
            level: edits.level,
            bornAfterSunset: edits.bornAfterSunset,
            meetingRhythm: edits.meetingRhythm
        ) else {
            throw MCPToolError("The student record could not be updated.")
        }
        var descriptions = edits.descriptions
        if let enrollment {
            // The one write of status and last day, departure cascade included.
            let change = repository.updateEnrollment(student, status: enrollment.status, lastDay: enrollment.lastDay)
            descriptions += enrollmentDescriptions(student, change: change)
        }
        guard modelContext.safeSave() else {
            throw MCPToolError("The student changes could not be saved.")
        }
        return "Updated \(student.fullName): \(descriptions.joined(separator: ", "))."
    }

    private struct StudentEdits {
        var firstName: String?
        var lastName: String?
        var birthday: Date?
        var nickname: String?
        var level: CDStudent.Level?
        var bornAfterSunset: Bool?
        var meetingRhythm: MeetingRhythmChoice?
        var descriptions: [String] = []
    }

    private static func parseStudentEdits(from arguments: [String: JSONValue]) throws -> StudentEdits {
        var edits = StudentEdits()
        // An empty nickname is meaningful (it clears the field), so read
        // the raw value rather than requireString.
        if let nickname = arguments["nickname"]?.stringValue?.trimmed() {
            edits.nickname = nickname
            edits.descriptions.append(nickname.isEmpty ? "cleared nickname" : "nickname → \"\(nickname)\"")
        }
        if let firstName = arguments["first_name"]?.stringValue?.trimmed(), !firstName.isEmpty {
            edits.firstName = firstName
            edits.descriptions.append("first name → \(firstName)")
        }
        if let lastName = arguments["last_name"]?.stringValue?.trimmed(), !lastName.isEmpty {
            edits.lastName = lastName
            edits.descriptions.append("last name → \(lastName)")
        }
        if let birthdayString = arguments["birthday"]?.stringValue?.trimmed(), !birthdayString.isEmpty {
            guard let birthday = isoDay.date(from: birthdayString) else {
                throw MCPToolError("Birthday must be formatted YYYY-MM-DD, got \"\(birthdayString)\".")
            }
            edits.birthday = birthday
            edits.descriptions.append("birthday → \(birthdayString)")
        }
        if let levelString = arguments["level"]?.stringValue?.trimmed(), !levelString.isEmpty {
            guard let level = CDStudent.Level.allCases.first(
                where: { $0.rawValue.lowercased() == levelString.lowercased() }
            ) else {
                let allowed = CDStudent.Level.allCases.map { $0.rawValue.lowercased() }
                    .joined(separator: ", ")
                throw MCPToolError("Level must be one of: \(allowed).")
            }
            edits.level = level
            edits.descriptions.append("level → \(level.rawValue.lowercased())")
        }
        if let bornAfterSunset = arguments["born_after_sunset"]?.boolValue {
            edits.bornAfterSunset = bornAfterSunset
            edits.descriptions.append("born after sunset → \(bornAfterSunset ? "yes" : "no")")
        }
        if let rhythm = try meetingRhythmArgument(arguments) {
            edits.meetingRhythm = rhythm
            edits.descriptions.append("meetings → \(rhythm.title.lowercased())")
        }
        return edits
    }

    /// Resolves a student from a tool argument that may be either an exact
    /// UUID (from list_students) or a name/nickname.
    static func resolveStudentReference(
        _ reference: String, in modelContext: NSManagedObjectContext
    ) throws -> CDStudent {
        if let id = UUID(uuidString: reference) {
            guard let student = StudentRepository(context: modelContext).fetchStudent(id: id) else {
                throw MCPToolError("No student with id \(reference) was found.")
            }
            return student
        }
        return try resolveStudent(named: reference, in: modelContext)
    }

    // MARK: - Update Observation

    static func updateObservationTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "update_observation",
            title: "Update Observation",
            description: "Edit an existing observation note by its id (as returned by "
                + "student_record (observations), search_notebook or schedule_for_range (unrecorded)): its "
                + "text, tags, flags, or which children it is about. Only the fields provided are changed. "
                + "New text on a quick note takes its \"to fill in\" tag off.",
            inputSchema: updateObservationSchema,
            annotations: .idempotentWrite,
            handler: { arguments in
                try undoingOnFailure(context()) { try updateObservation(arguments: arguments, in: $0) }
            }
        )
    }

    private static let updateObservationSchema: JSONValue = [
        "type": "object",
        "properties": [
            "note_id": [
                "type": "string",
                "description": "The observation's UUID from another notebook tool"
            ],
            "body": ["type": "string", "description": "Replacement observation text"],
            "student_names": [
                "type": "array",
                "items": ["type": "string"],
                "description": .string("The children the note is about. This REPLACES the "
                    + "note's current children rather than adding to them, so name every "
                    + "child it should carry, including any already on it. An empty list "
                    + "widens the note to the whole class. Former students can be named "
                    + "here, since correcting an old note is the usual reason to reassign one.")
            ],
            "tags": [
                "type": "array",
                "items": ["type": "string"],
                "description": "Replacement tag list (replaces all existing tags)"
            ],
            "needs_follow_up": [
                "type": "boolean",
                "description": "Flag or unflag the note for the follow-up inbox"
            ],
            "include_in_report": [
                "type": "boolean",
                "description": "The note's include-in-report flag. It is kept on the note, but the app no longer makes reports from it (taken out on 2026-11-21)"
            ]
        ],
        "required": ["note_id"]
    ]

    private static func updateObservation(
        arguments: [String: JSONValue], in modelContext: NSManagedObjectContext
    ) throws -> String {
        let idString = try requireString(arguments, "note_id")
        guard let noteID = UUID(uuidString: idString) else {
            throw MCPToolError("note_id must be a UUID from another notebook tool.")
        }

        // Parsed before the note is touched, so an unknown or ambiguous name
        // fails without leaving a half-applied edit behind.
        let edits = try parseNoteEdits(from: arguments, in: modelContext)
        guard !edits.descriptions.isEmpty else {
            throw MCPToolError(
                "No changes were provided. Pass body, student_names, tags, needs_follow_up, "
                    + "or include_in_report."
            )
        }

        let repository = NoteRepository(context: modelContext)
        guard let note = repository.fetchNote(id: noteID) else {
            throw MCPToolError("No observation with id \(idString) was found.")
        }
        // Reassigning the children leaves the presentation relationship alone,
        // the way UnifiedNoteEditor does: it attaches a note to its context
        // only when the note is first created, never on a later edit.
        let keptPresentationLink = edits.studentIDs != nil && note.lessonAssignment != nil
        let (scope, descriptions) = resolvedNoteScope(
            studentIDs: edits.studentIDs, descriptions: edits.descriptions, for: note
        )
        // "social" files under the notebook's "Social|Purple" (domain logic review A10).
        var tags = edits.tags.map {
            TagHelper.canonicalTags($0, existing: TagHelper.noteTagVocabulary(in: modelContext))
        }
        // New words fill in a quick note, so its "to fill in" tag comes off,
        // even when the same call lists it again (`QuickNote`).
        let filledIn = edits.body != nil && QuickNote.isWaiting(note)
        if edits.body != nil, let current = tags ?? (QuickNote.isWaiting(note) ? note.tagsArray : nil) {
            tags = QuickNote.removingTag(from: current)
        }

        repository.updateNote(
            id: noteID,
            body: edits.body,
            tags: tags,
            scope: scope,
            includeInReport: edits.includeInReport,
            needsFollowUp: edits.needsFollowUp
        )
        guard modelContext.safeSave() else {
            throw MCPToolError("The observation changes could not be saved.")
        }
        announceSavedNote(noteID)
        let linkNote = keptPresentationLink ? " Still linked to its presentation." : ""
        let filledNote = filledIn ? " The quick note is filled in (its \"\(QuickNote.tagName)\" tag is off)." : ""
        return "Updated observation [note id=\(idString)]: "
            + descriptions.joined(separator: ", ") + ".\(linkNote)\(filledNote)"
    }

    /// The parsed shape of an `update_observation` request: what to hand
    /// `NoteRepository`, and the receipt lines naming each change.
    private struct NoteEdits {
        var body: String?
        var tags: [String]?
        /// The children `student_names` named; empty when it named none.
        var studentIDs: [UUID]?
        var includeInReport: Bool?
        var needsFollowUp: Bool?
        var descriptions: [String] = []
    }

    private static func parseNoteEdits(
        from arguments: [String: JSONValue], in modelContext: NSManagedObjectContext
    ) throws -> NoteEdits {
        var edits = NoteEdits()
        if let body = arguments["body"]?.stringValue?.trimmed() {
            guard !body.isEmpty else {
                throw MCPToolError("The replacement body cannot be empty.")
            }
            edits.body = body
            edits.descriptions.append("body")
        }
        if arguments["tags"] != nil {
            edits.tags = stringArrayArgument(arguments, "tags")
            edits.descriptions.append("tags")
        }
        if let needsFollowUp = arguments["needs_follow_up"]?.boolValue {
            edits.needsFollowUp = needsFollowUp
            edits.descriptions.append(needsFollowUp ? "flagged for follow-up" : "follow-up cleared")
        }
        if let includeInReport = arguments["include_in_report"]?.boolValue {
            edits.includeInReport = includeInReport
            edits.descriptions.append(includeInReport ? "included in reports" : "excluded from reports")
        }
        if let reassignment = try parseNoteScope(arguments, in: modelContext) {
            edits.studentIDs = reassignment.ids
            edits.descriptions.append(reassignment.description)
        }
        return edits
    }

    /// The children `student_names` names. The list replaces the note's
    /// children the way `update_todo` does, and an empty list reads as
    /// `UnifiedNoteEditor` reads an empty selection (`resolvedNoteScope`): the
    /// whole class, or a presentation's children for a note on one.
    private static func parseNoteScope(
        _ arguments: [String: JSONValue], in modelContext: NSManagedObjectContext
    ) throws -> (ids: [UUID], description: String)? {
        guard let entries = arguments["student_names"]?.arrayValue else { return nil }
        let names = entries.compactMap { $0.stringValue?.trimmed() }.filter { !$0.isEmpty }
        let students = try names.map { try resolveStudentReference($0, in: modelContext) }.uniqueByID
        let ids = students.compactMap(\.id)
        guard ids.count == students.count else {
            throw MCPToolError("A matched student record has no identifier.")
        }
        guard !ids.isEmpty else { return (ids, wholeClassDescription) }
        return (ids, "now about \(students.map(\.fullName).joined(separator: ", "))")
    }
}
