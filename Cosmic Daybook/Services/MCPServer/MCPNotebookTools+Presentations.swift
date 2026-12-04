//
//  MCPNotebookTools+Presentations.swift
//  Cosmic Daybook
//
//  Filing a presentation the guide describes in prose: the lesson they gave,
//  who was there, and what they noticed.
//
//  The write runs the same lifecycle as the in-app capture review
//  (LifecycleService.recordPresentation + PresentationOutcomePersistenceService),
//  so a presentation filed over MCP is indistinguishable from one recorded
//  in the command bar.
//

import CoreData
import Foundation

extension MCPNotebookTools {

    // MARK: - Tool

    static func recordPresentationTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "record_presentation",
            title: "Record Presentation",
            description: "Record a lesson the guide gave, with what they observed and what they decided for "
                + "each child (practice, follow-up work, re-present, ready for the next lesson, keep "
                + "observing); each observation is linked to the presentation. A plan already waiting "
                + "for those same students is completed rather than duplicated, and the same lesson, "
                + "students and day filed twice updates the first. A new record for a child who "
                + "already has the lesson is refused unless purpose says why she is having it again; "
                + "re-filing the same day, and completing a plan, are exempt. Pass "
                + "planned_presentation_id to complete a particular plan even when the group differs. "
                + "Practice and follow-up work come back for a check the school day before the child's "
                + "next planned lesson in the sequence (three school days later with none), and the reply "
                + "names any child still practicing an earlier lesson in it. Use find_lessons first "
                + "so the lesson is unambiguous. To file a whole day pass presentations, an array of "
                + "these same fields: every name is checked before anything is written and one save "
                + "covers them all.",
            inputSchema: recordPresentationSchema,
            annotations: .write,
            handler: { arguments in
                let modelContext = context()
                // One lesson table for the whole call, however many items name a lesson.
                let lessons = LessonReferences(in: modelContext)
                let filings: [PresentationFiling]
                if let batch = arguments["presentations"]?.arrayValue {
                    guard !batch.isEmpty else {
                        throw MCPToolError("presentations is empty — list at least one presentation.")
                    }
                    filings = try batch.enumerated().map { index, item in
                        guard let fields = item.objectValue else {
                            throw MCPToolError("presentations[\(index)] must be an object.")
                        }
                        do {
                            return try makeFiling(arguments: fields, lessons: lessons, in: modelContext)
                        } catch let error as MCPToolError {
                            throw MCPToolError("presentations[\(index)]: \(error.message)")
                        }
                    }
                } else {
                    filings = [try makeFiling(arguments: arguments, lessons: lessons, in: modelContext)]
                }
                return try file(filings, in: modelContext)
            }
        )
    }

    // MARK: - Filing

    /// One `record_presentation` call with every reference resolved to a
    /// record. Built before anything is written, so a bad name or date fails
    /// the call without leaving a half-filed presentation behind.
    struct PresentationFiling {
        let lesson: CDLesson
        let lessonID: UUID
        /// The plan `planned_presentation_id` names, not yet given.
        let plan: CDLessonAssignment?
        let students: [CDStudent]
        let studentIDs: [UUID]
        let presentedAt: Date
        /// Why a lesson already on record is being given again, when it is.
        let purpose: RepeatPurpose?
        let groupObservation: String
        let observations: [UUID: String]
        /// Students whose observation the guide flagged for the follow-up inbox.
        let followUpIDs: Set<UUID>
        /// The guide's decision per child, in `student_observations` order.
        let outcomes: [CaptureFollowUpPersistence.Entry]
    }

    private static func makeFiling(
        arguments: [String: JSONValue], lessons: LessonReferences, in modelContext: NSManagedObjectContext
    ) throws -> PresentationFiling {
        let plan = try plannedPresentation(arguments, in: modelContext)
        let lesson = try filingLesson(arguments, plan: plan, lessons: lessons, in: modelContext)
        guard let lessonID = lesson.id else {
            throw MCPToolError("\"\(lesson.name)\" has no saved identifier and cannot be presented.")
        }
        try requireGivable(lesson, toBe: "recorded")

        let names = stringArrayArgument(arguments, "student_names")
        guard !names.isEmpty else {
            throw MCPToolError("At least one student name is required.")
        }
        let students = try names.map { try resolveStudentReference($0, in: modelContext) }.uniqueByID
        let studentIDs = students.compactMap(\.id)
        guard studentIDs.count == students.count else {
            throw MCPToolError("A matched student record has no identifier.")
        }

        if let plan, Set(plan.resolvedStudentIDs).isDisjoint(with: studentIDs) {
            throw MCPToolError(
                "None of these children is on that plan, so it can't be the one given. Name who was "
                    + "there from the plan, or leave planned_presentation_id out."
            )
        }

        let observed = try studentObservations(arguments, presented: studentIDs, in: modelContext)
        return PresentationFiling(
            lesson: lesson,
            lessonID: lessonID,
            plan: plan,
            students: students,
            studentIDs: studentIDs,
            presentedAt: try dayArgument(arguments, "date") ?? Date(),
            purpose: try RepeatPurpose.argument(arguments),
            groupObservation: arguments["group_observation"]?.stringValue?.trimmed() ?? "",
            observations: observed.bodies,
            followUpIDs: observed.followUpIDs,
            outcomes: observed.outcomes
        )
    }

    /// What `student_observations` said: each child's note text, who was
    /// flagged for the inbox, and the guide's decisions.
    private struct ParsedObservations {
        let bodies: [UUID: String]
        let followUpIDs: Set<UUID>
        let outcomes: [CaptureFollowUpPersistence.Entry]
    }

    /// Parses `student_observations`, refusing an observation about a child who
    /// is not in `student_names` — that is the model mis-reading the account,
    /// not a note to file quietly against the wrong presentation.
    private static func studentObservations(
        _ arguments: [String: JSONValue],
        presented studentIDs: [UUID],
        in modelContext: NSManagedObjectContext
    ) throws -> ParsedObservations {
        var bodies: [UUID: String] = [:]
        var followUpIDs: Set<UUID> = []
        var outcomes: [CaptureFollowUpPersistence.Entry] = []

        for entry in arguments["student_observations"]?.arrayValue ?? [] {
            guard let fields = entry.objectValue else {
                throw MCPToolError("Each student_observations entry must be an object.")
            }
            let student = try resolveStudentReference(requireString(fields, "student"), in: modelContext)
            guard let studentID = student.id, studentIDs.contains(studentID) else {
                throw MCPToolError(
                    "\(student.fullName) has an observation but is not in student_names. List every "
                        + "child the lesson was given to, or file that note with create_observation."
                )
            }
            let body = try requireString(fields, "observation")
            bodies[studentID] = bodies[studentID].map { "\($0)\n\n\(body)" } ?? body
            if fields["needs_follow_up"]?.boolValue == true {
                followUpIDs.insert(studentID)
            }
            if let raw = nonEmpty(fields["follow_up"]?.stringValue) {
                guard let argument = FollowUpArgument(rawValue: raw) else {
                    let allowed = FollowUpArgument.allCases.map(\.rawValue).joined(separator: ", ")
                    throw MCPToolError("follow_up must be one of \(allowed), not \"\(raw)\".")
                }
                outcomes.append(CaptureFollowUpPersistence.Entry(
                    studentID: studentID,
                    observation: body,
                    followUp: argument.outcome,
                    followUpDetail: fields["follow_up_detail"]?.stringValue ?? ""
                ))
            }
        }
        return ParsedObservations(bodies: bodies, followUpIDs: followUpIDs, outcomes: outcomes)
    }

    /// One presentation's written rows, before the save.
    private struct FiledPresentation {
        let filing: PresentationFiling
        let assignment: CDLessonAssignment
        let origin: PresentationOrigin
        let noteCount: Int
        /// One of the observations filed, for the note lists' announcement.
        let firstNoteID: UUID?
        let workCount: Int
        /// The receipt's account of the regive guard, empty unless a purpose
        /// was given.
        let repeatNote: String
        /// One line per child still practicing an earlier lesson in the sequence.
        let warnings: [String]
    }

    private static func file(
        _ filings: [PresentationFiling], in modelContext: NSManagedObjectContext
    ) throws -> String {
        try refuseSharedPlans(filings)
        // The sequences, read once: practice timing and the warnings both ask.
        let sequences = WorkToShowFirst.Sequences(lessons: DataQueryService(context: modelContext).fetchAllLessons())
        // The record is read once, before anything is resolved or written, so
        // the guard and the second-pass flag both see it as it stands; a lesson
        // an earlier filing in this call wrote is read again (`fileInOrder`).
        let index = PresentationRecordIndex(
            lessonIDs: Set(filings.map { $0.lessonID.uuidString }), in: modelContext
        )
        // Filed in date order, so the repeat guard and the plan a giving
        // claims don't depend on the order the caller listed them in: an
        // earlier day listed second used to slip past the guard. The receipts
        // keep the caller's order.
        let order: [Int] = filings.indices.sorted { lhs, rhs in
            let left = filings[lhs].presentedAt
            let right = filings[rhs].presentedAt
            return left != right ? left < right : lhs < rhs
        }
        // Every presentation in the call lands, or none does; a refusal or a
        // failed save undoes only this call's rows.
        // Every lesson the call records, with its children: a plan for one of
        // them is being given now, so it doesn't time another lesson's practice.
        let recordedNow = Dictionary(
            filings.map { ($0.lessonID, Set($0.studentIDs)) }, uniquingKeysWith: { $0.union($1) }
        )
        let filed: [FiledPresentation] = try undoingOnFailure(modelContext) { modelContext in
            let filed: [FiledPresentation]
            do {
                filed = try fileInOrder(
                    order.map { filings[$0] }, index: index, sequences: sequences,
                    recordedNow: recordedNow, in: modelContext
                )
            } catch let error as MCPToolError {
                throw error
            } catch {
                throw MCPToolError("The presentation could not be recorded", underlying: error)
            }
            guard modelContext.safeSave() else {
                throw MCPToolError("The presentation could not be saved.")
            }
            return filed
        }
        // The note lists wait for this rather than watching the store (#48).
        announceSavedNote(filed.lazy.compactMap(\.firstNoteID).first)

        // `fileInOrder` returns one per filing, in the order given, or throws.
        let receipts: [String] = zip(order, filed)
            .sorted { lhs, rhs in lhs.0 < rhs.0 }
            .map { pair in receipt(for: pair.1) }
        guard receipts.count > 1 else { return receipts[0] }
        return "Filed \(receipts.count) presentation(s):\n" + receipts.map { "- \($0)" }.joined(separator: "\n")
    }

    /// Resolves and writes each filing in turn, so each one sees what the
    /// filings before it in the call wrote. Deciding them all first let two
    /// givings of one lesson claim the same waiting plan (the second re-dated
    /// it, and Monday's giving disappeared) and let a duplicate become two
    /// records. Now a plan the first completed is no longer waiting, the same
    /// lesson, children and day filed again updates the record just made, and
    /// a second giving on another day is a repeat for the guard.
    ///
    /// A filing the guard refuses is held back, its new draft removed so no
    /// later filing takes it for a plan, and the call is refused once every
    /// filing has been looked at, naming them all; the caller's undo scope
    /// takes back whatever was written.
    private static func fileInOrder(
        _ filings: [PresentationFiling], index: PresentationRecordIndex,
        sequences: WorkToShowFirst.Sequences,
        recordedNow: [UUID: Set<UUID>],
        in modelContext: NSManagedObjectContext
    ) throws -> [FiledPresentation] {
        var filed: [FiledPresentation] = []
        var refused: [ResolvedFiling] = []
        var writtenLessons: Set<String> = []
        for filing in filings {
            let lessonID = filing.lessonID.uuidString
            // Unsaved rows are part of the read, so a lesson written earlier in
            // this call is read again with them.
            let record = writtenLessons.contains(lessonID)
                ? PresentationRecordIndex(lessonIDs: [lessonID], in: modelContext)
                : index
            let resolved = resolve(filing, index: record, in: modelContext)
            guard resolved.conflicts.isEmpty || filing.purpose != nil else {
                if resolved.origin == .newRecord {
                    modelContext.delete(resolved.assignment)
                }
                refused.append(resolved)
                continue
            }
            filed.append(try write(
                resolved, index: record, sequences: sequences, recordedNow: recordedNow, in: modelContext
            ))
            writtenLessons.insert(lessonID)
        }
        try refuseUnexplainedRepeats(refused)
        return filed
    }

    /// Writes one presentation, its notes, and the guide's decisions into the
    /// context without saving, so a batch lands or rolls back as a whole.
    private static func write(
        _ resolved: ResolvedFiling,
        index: PresentationRecordIndex,
        sequences: WorkToShowFirst.Sequences,
        recordedNow: [UUID: Set<UUID>],
        in modelContext: NSManagedObjectContext
    ) throws -> FiledPresentation {
        let filing = resolved.filing
        let assignment = try record(resolved, in: modelContext)
        let notes = try PresentationOutcomePersistenceService.persistObservations(
            groupObservation: filing.groupObservation,
            studentObservations: filing.observations,
            studentIDs: filing.studentIDs,
            presentationID: assignment.id,
            // A presentation filed for an earlier day: its notes carry that day.
            observedOn: filing.presentedAt,
            context: modelContext
        )

        for note in notes {
            if case .student(let studentID) = note.scope, filing.followUpIDs.contains(studentID) {
                note.needsFollowUp = true
            }
        }

        var workCount = 0
        if !filing.outcomes.isEmpty, let presentationID = assignment.id {
            workCount = try persistOutcomes(
                filing, assignment: assignment, presentationID: presentationID,
                sequences: sequences, recordedNow: recordedNow, in: modelContext
            )
        }

        if let purpose = filing.purpose {
            recordRepeatIntent(
                RepeatIntent(
                    purpose: purpose, conflicts: resolved.conflicts,
                    lessonID: filing.lessonID.uuidString, index: index
                ),
                draft: assignment, plannedOn: filing.presentedAt, in: modelContext
            )
        }

        return FiledPresentation(
            filing: filing, assignment: assignment, origin: resolved.origin,
            noteCount: notes.count, firstNoteID: notes.lazy.compactMap(\.id).first, workCount: workCount,
            repeatNote: repeatReceipt(
                filing.purpose, conflicts: resolved.conflicts.count, of: filing.students.count
            ),
            warnings: practiceWarningLines(
                lessonID: filing.lessonID.uuidString, studentIDs: filing.studentIDs,
                sequences: sequences, in: modelContext
            )
        )
    }

    // MARK: - Receipt

    private static func receipt(for filed: FiledPresentation) -> String {
        let filing = filed.filing
        let opening: String
        switch filed.origin {
        case .alreadyRecorded:
            opening = "Updated the presentation already recorded"
        case .plannedLesson:
            opening = "Recorded the lesson planned for them"
        case .newRecord:
            opening = "Recorded"
        }
        let id = filed.assignment.id?.uuidString ?? "unknown"
        let who = filing.students.map(\.fullName).joined(separator: ", ")
        let notes = filed.noteCount == 0 ? "no observations linked" : "\(filed.noteCount) observation(s) linked"
        var text = "\(opening) [presentation id=\(id)]: \(filing.lesson.name) "
            + "to \(who) on \(dayString(filing.presentedAt)) — \(notes)\(filed.repeatNote)."

        if !filing.outcomes.isEmpty {
            let names = Dictionary(filing.students.compactMap { student in
                student.id.map { ($0, student.fullName) }
            }, uniquingKeysWith: { first, _ in first })
            let decisions = filing.outcomes.map { entry in
                "\(names[entry.studentID] ?? "?") — \(entry.followUp.displayName.lowercased())"
            }
            text += " Decisions: \(decisions.joined(separator: "; "))."
            if filed.workCount > 0 {
                text += " \(filed.workCount) work item(s) created."
            }
        }
        return text + practiceWarningSuffix(filed.warnings)
    }
}
