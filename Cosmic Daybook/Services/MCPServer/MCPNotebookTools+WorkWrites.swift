//
//  MCPNotebookTools+WorkWrites.swift
//  Cosmic Daybook
//
//  Assigning work and moving it along.
//
//  Writes go through WorkAssignmentService and WorkLogService — the same paths
//  the Quick New Work sheet and the work detail screen use — so work assigned
//  or completed over MCP carries the same participant rows, assignment id,
//  check-ins and completion history as work created in the app.
//

import CoreData
import Foundation

extension MCPNotebookTools {

    // MARK: - Assigning Work

    static func assignWorkTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "assign_work",
            title: "Assign Work",
            description: "Give one or more students work following a lesson. Creates the "
                + "work the same way the in-app Quick New Work sheet does — participant rows, "
                + "track links, and a link back to the presentation the work follows. Assigning "
                + "to several students creates one work item each, linked to one another.",
            inputSchema: assignWorkSchema,
            annotations: .write,
            handler: { arguments in
                try undoingOnFailure(context()) { try assignWork(arguments: arguments, in: $0) }
            }
        )
    }

    private static let assignWorkSchema: JSONValue = [
        "type": "object",
        "properties": [
            "lesson": [
                "type": "string",
                "description": "The lesson the work follows: a lesson id from find_lessons, or its exact name"
            ],
            "student_names": [
                "type": "array",
                "items": ["type": "string"],
                "minItems": 1,
                "description": "The students to assign it to"
            ],
            "title": [
                "type": "string",
                "description": "What the work is, in the guide's words (defaults to the lesson name)"
            ],
            "kind": [
                "type": "string",
                "enum": ["practiceLesson", "followUpAssignment", "research", "report", "bookClub"],
                "description": "practiceLesson, followUpAssignment, research (a project), report, or bookClub"
            ],
            "due_date": [
                "type": "string",
                "description": "When it is due, YYYY-MM-DD (optional)"
            ],
            "check_in_date": [
                "type": "string",
                "description": "Schedule a check-in on this day, YYYY-MM-DD (optional)"
            ],
            "check_in_purpose": [
                "type": "string",
                "description": "What the check-in is for (optional)"
            ]
        ],
        "required": ["lesson", "student_names"]
    ]

    /// Everything `assign_work` needs, resolved and validated before any
    /// managed object is created — so a bad argument fails before a partial
    /// write lands in the context.
    private struct WorkAssignment {
        let lesson: CDLesson
        let lessonID: UUID
        let students: [CDStudent]
        let studentIDs: [UUID]
        let title: String
        let kind: WorkKind?
        let dueDate: Date?
        /// The asked-for day, or the next school day after it.
        let checkInDate: Date?
        /// " (… is not a school day, so it moved forward to …)", or empty.
        let checkInDetour: String
        let checkInPurpose: String
    }

    private static func makeAssignment(
        arguments: [String: JSONValue], in modelContext: NSManagedObjectContext
    ) throws -> WorkAssignment {
        let lesson = try resolveLessonReference(requireString(arguments, "lesson"), in: modelContext)
        guard let lessonID = lesson.id else {
            throw MCPToolError("\"\(lesson.name)\" has no saved identifier, so work cannot hang off it.")
        }
        let names = stringArrayArgument(arguments, "student_names")
        guard !names.isEmpty else {
            throw MCPToolError("At least one student name is required.")
        }
        let students = try names.map { try resolveStudentReference($0, in: modelContext) }.uniqueByID
        // As the app refuses (`WorkRepository`): only a child who has left. One
        // leaving on Friday is still in class and can be given work until then.
        let former = students.filter { $0.hasLeft() }
        if !former.isEmpty {
            // Names resolve against every student on file, so a former student
            // still matches; she is refused here with her status rather than
            // quietly put back on the roster through a work item.
            let described = former.map { "\($0.fullName) (\($0.enrollmentStatusRaw))" }.joined(separator: ", ")
            throw MCPToolError(
                "Work can only be assigned to children still in the class. Already left: \(described). "
                    + "list_students shows the current roster."
            )
        }
        let studentIDs = students.compactMap(\.id)
        guard studentIDs.count == students.count else {
            throw MCPToolError("A matched student record has no identifier.")
        }
        // A closed day lands on the next open one, as add_check_in_on does.
        let askedCheckIn = try dayArgument(arguments, "check_in_date").map(AppCalendar.startOfDay)
        let checkInDate = askedCheckIn.map { YearPlanPacing.schoolDay(onOrAfter: $0, in: modelContext) }
        var detour = ""
        if let askedCheckIn, let checkInDate, checkInDate != askedCheckIn {
            detour = " (\(dayString(askedCheckIn)) is not a school day, so it moved forward to "
                + "\(dayString(checkInDate)))"
        }
        return WorkAssignment(
            lesson: lesson,
            lessonID: lessonID,
            students: students,
            studentIDs: studentIDs,
            title: nonEmpty(arguments["title"]?.stringValue) ?? lesson.name,
            kind: try workKindArgument(arguments, "kind"),
            dueDate: try dayArgument(arguments, "due_date"),
            checkInDate: checkInDate,
            checkInDetour: detour,
            checkInPurpose: nonEmpty(arguments["check_in_purpose"]?.stringValue) ?? ""
        )
    }

    private static func assignWork(
        arguments: [String: JSONValue], in modelContext: NSManagedObjectContext
    ) throws -> String {
        let assignment = try makeAssignment(arguments: arguments, in: modelContext)
        let created = try createWork(for: assignment, in: modelContext)

        guard modelContext.safeSave() else {
            throw MCPToolError("The work could not be saved.")
        }

        let ids = created.compactMap { $0.id?.uuidString }
            .map { "[work id=\($0)]" }
            .joined(separator: " ")
        let who = assignment.students.map(\.fullName).joined(separator: ", ")
        let due = assignment.dueDate.map { ", due \(dayString($0))" } ?? ""
        let check = assignment.checkInDate.map { ", check-in \(dayString($0))\(assignment.checkInDetour)" } ?? ""
        return "Assigned \"\(assignment.title)\" to \(who)\(due)\(check). \(ids)"
    }

    /// Through `WorkAssignmentService`, the one way work is given, as Quick
    /// New Work does: one row per child sharing an assignment id, the
    /// check-in on a school day, and each copy naming the others (domain
    /// logic review 2026-11-20, A3). `due_date` sets only the due date; the
    /// check day is the check-in's.
    private static func createWork(
        for assignment: WorkAssignment, in modelContext: NSManagedObjectContext
    ) throws -> [CDWorkModel] {
        do {
            return try WorkAssignmentService(context: modelContext).create(.init(
                lessonID: assignment.lessonID,
                studentIDs: assignment.studentIDs,
                title: assignment.title,
                kind: assignment.kind,
                dueDate: assignment.dueDate,
                checkIn: assignment.checkInDate.map {
                    WorkAssignmentService.CheckIn(day: $0, purpose: assignment.checkInPurpose)
                }
            )).works
        } catch {
            throw MCPToolError("The work could not be created", underlying: error)
        }
    }

    private static func workKindArgument(
        _ arguments: [String: JSONValue], _ key: String
    ) throws -> WorkKind? {
        guard let raw = nonEmpty(arguments[key]?.stringValue) else { return nil }
        guard let kind = WorkKind(rawValue: raw) else {
            let allowed = WorkKind.allCases.map(\.rawValue).joined(separator: ", ")
            throw MCPToolError("\(key) must be one of: \(allowed). Got \"\(raw)\".")
        }
        return kind
    }

    // MARK: - Updating Work

    static func updateWorkTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "update_work",
            title: "Update Work",
            description: "Change a work item: log its status (the one verdict per child — "
                + "active and review keep it open; mastered, complete (Finished: done, with no "
                + "verdict and no mastery, for work where mastery doesn't apply), keepPracticing and "
                + "incomplete close it, record the completion, mark the day's check-in done and skip later ones, so "
                + "it leaves the schedule), set or clear its due date, record which student "
                + "finished a row several children share, schedule a new check-in, complete a scheduled "
                + "check-in (which also closes the work's linked todos, named in the reply), or move a "
                + "scheduled check-in to another day. A new or moved check-in goes on every linked "
                + "copy unless this child only is asked for. A status applies to every linked copy of the work unless "
                + "students names some of them. Only the fields provided are changed.",
            inputSchema: updateWorkSchema,
            annotations: .idempotentWrite,
            handler: { arguments in
                try undoingOnFailure(context()) { try updateWork(arguments: arguments, in: $0) }
            }
        )
    }

    private static let updateWorkSchema: JSONValue = [
        "type": "object",
        "properties": [
            "work_id": [
                "type": "string",
                "description": "The work item's id"
            ],
            "status": [
                "type": "string",
                "enum": ["active", "review", "mastered", "complete", "finished", "keepPracticing", "incomplete"],
                "description": .string("The work's one status: active (Working) and review (Needs Review) "
                    + "keep it open; mastered, keepPracticing and incomplete close and log it, and "
                    + "complete (Finished; finished is accepted too) closes it with no verdict. Finished "
                    + "is never mastery: use it when the work is done and mastery doesn't apply")
            ],
            "outcome": [
                "type": "string",
                "enum": ["mastered", "needsMorePractice", "needsReview", "incomplete", "notApplicable"],
                "description": .string("Deprecated — the old completion outcome, folded into status: mastered → "
                    + "mastered, needsMorePractice → keepPracticing, incomplete → incomplete, the rest → complete")
            ],
            "due_date": [
                "type": "string",
                "description": "New due date, YYYY-MM-DD"
            ],
            "clear_due_date": [
                "type": "boolean",
                "description": "Remove the due date entirely"
            ],
            "completed_by": [
                "type": "string",
                "description": .string("Only for a row several children share: records that child's "
                    + "finish and leaves the item open for the others; when the last child on it has "
                    + "finished, the item closes as Finished. Refused beside a closing status (the status "
                    + "records the finish itself); refused on a child's own linked copy or a row with "
                    + "only one child (log that child's status instead); and a classmate named on a "
                    + "linked copy is refused with their own copy's id")
            ],
            "complete_check_in_on": [
                "type": "string",
                "description": .string("Mark the check-in scheduled for this day as completed, "
                    + "YYYY-MM-DD. The work's linked todos close with it, and the reply names them")
            ],
            "move_check_in_from": [
                "type": "string",
                "description": .string("Move the check-in scheduled on this day, YYYY-MM-DD; "
                    + "pair with move_check_in_to. On work assigned to several children the "
                    + "linked copies move together unless move_check_in_for_this_child_only is set")
            ],
            "move_check_in_to": [
                "type": "string",
                "description": .string("The day the check-in moves to, YYYY-MM-DD. A day the school "
                    + "is closed moves forward to the next open one, and the reply says so")
            ],
            "move_check_in_for_this_child_only": [
                "type": "boolean",
                "description": .string("Move only this row's check-in and leave the linked copies "
                    + "on their day; the reply says how many stayed")
            ],
            "add_check_in_on": [
                "type": "string",
                "description": .string("Schedule a new check-in on this day, YYYY-MM-DD. A day the school "
                    + "is closed moves forward to the next open one, and the reply says so. A day that "
                    + "already has a scheduled or completed check-in gets no second one. On work assigned "
                    + "to several children every linked copy gets it unless "
                    + "add_check_in_for_this_child_only is set")
            ],
            "add_check_in_purpose": [
                "type": "string",
                "description": .string("What the new check-in is for, e.g. \"Look at her indirect-object "
                    + "sentence diagrams\"; pair with add_check_in_on")
            ],
            "add_check_in_for_this_child_only": [
                "type": "boolean",
                "description": .string("Add the new check-in to this row only, not the linked copies; "
                    + "the reply says how many got none")
            ],
            "students": [
                "type": "array",
                "items": ["type": "string"],
                "description": .string("With status: log it only for these children's rows. Default is "
                    + "every linked copy; a shared project row can only be logged for everyone")
            ],
            "note": [
                "type": "string",
                "description": "A note filed with the status, or against a completed_by completion"
            ]
        ],
        "required": ["work_id"]
    ]

    private static func updateWork(
        arguments: [String: JSONValue], in modelContext: NSManagedObjectContext
    ) throws -> String {
        let work = try resolveWork(requireString(arguments, "work_id"), in: modelContext)
        guard let workID = work.id else {
            throw MCPToolError("That work item has no identifier.")
        }

        // One argument refused after another was applied undoes the earlier
        // edit too: the handler runs the whole call in `undoingOnFailure`.
        var changes: [String] = []
        changes += try applyStudentCompletion(arguments, to: work, workID: workID, in: modelContext)
        changes += try applyCheckInCompletion(arguments, to: work, in: modelContext)
        changes += try applyCheckInMove(arguments, to: work, in: modelContext)
        changes += try applyDueDate(arguments, to: work)
        changes += try applyStatus(arguments, to: work, workID: workID, in: modelContext)
        // Every line so far is a write; the add's lines may not be.
        let wroteBeforeAdd = !changes.isEmpty
        // After the status, so a call that reopens the work can add a
        // check-in to it, and one that closes it can't.
        let add = try applyCheckInAdd(arguments, to: work, in: modelContext)
        changes += add.lines
        let wroteSomething = wroteBeforeAdd || add.added > 0

        guard !changes.isEmpty else {
            throw MCPToolError("Nothing to change — pass at least one field to update.")
        }
        // An add that found a check-in on the day everywhere changed nothing,
        // so the call stays out of the write journal.
        if !wroteSomething { MCPCallOutcome.markNothingWritten() }
        guard modelContext.safeSave() else {
            throw MCPToolError("The work could not be updated.")
        }
        return "[work id=\(workID.uuidString)] \(title(of: work)): "
            + changes.joined(separator: ", ") + "."
    }

    private static func applyDueDate(
        _ arguments: [String: JSONValue], to work: CDWorkModel
    ) throws -> [String] {
        if arguments["clear_due_date"]?.boolValue == true {
            work.dueAt = nil
            return ["cleared the due date"]
        }
        guard let due = try dayArgument(arguments, "due_date") else { return [] }
        work.dueAt = due
        return ["due \(dayString(due))"]
    }
}
