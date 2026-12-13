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
            description: "Record a lesson the guide gave, with what they observed and each child's outcome "
                + "in the app's Given words (had it, the default; practising or follow_up, one or the "
                + "other, each making one work item, follow-up titled from follow_up_text; mastered; not "
                + "ready or absent, who are not recorded and stay planned); each observation is linked to "
                + "the presentation. "
                + "Everyone recorded is ready for the next lesson in the sequence, queued with no date. "
                + "A plan already waiting "
                + "for those same students is completed rather than duplicated, and the same lesson, "
                + "students and day filed twice updates the first. A new record for a child who "
                + "already has the lesson is refused unless purpose says why she is having it again; "
                + "re-filing the same day, and completing a plan, are exempt. Pass "
                + "planned_presentation_id to complete a particular plan even when the group differs. "
                + "Practice and follow-up work get no due date and no check-in, and the reply "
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
        /// The guide's decision per recorded child, in `student_observations` order.
        let outcomes: [CaptureFollowUpPersistence.Entry]
        /// The words the guide used, per child, for the receipt.
        let words: [(studentID: UUID, word: FollowUpArgument)]
        /// Recorded children marked mastered.
        let masteredIDs: Set<UUID>
        /// Named children not recorded (not ready, absent): they stay planned.
        let notRecorded: [CDStudent]
        /// Shaky, Needed first and why not ready.
        let flow: LessonFlowChoices
        /// follow_up_together: the follow-ups are one piece of work.
        let together: Bool

        /// The decisions to write: the guide's, and Had it for every other
        /// recorded child, unless the record was already there (filing again
        /// to add a note changes nobody's decision).
        func entries(for origin: PresentationOrigin) -> [CaptureFollowUpPersistence.Entry] {
            guard origin != .alreadyRecorded else { return outcomes }
            let decided = Set(outcomes.map(\.studentID))
            return outcomes + studentIDs.filter { !decided.contains($0) }.map {
                CaptureFollowUpPersistence.Entry(
                    studentID: $0, observation: "", followUp: .readyForNextLesson, followUpDetail: ""
                )
            }
        }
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
        let named = try names.map { try resolveStudentReference($0, in: modelContext) }.uniqueByID
        guard named.allSatisfy({ $0.id != nil }) else {
            throw MCPToolError("A matched student record has no identifier.")
        }
        let observed = try studentObservations(arguments, presented: named.compactMap(\.id), in: modelContext)
        let students = named.filter { $0.id.map { !observed.notRecorded.contains($0) } ?? false }
        let studentIDs = students.compactMap(\.id)
        guard !studentIDs.isEmpty else {
            throw MCPToolError(
                "Everyone named is marked not_ready or absent, so nothing was recorded. They stay planned."
            )
        }

        if let plan, Set(plan.resolvedStudentIDs).isDisjoint(with: studentIDs) {
            throw MCPToolError(
                "None of these children is on that plan, so it can't be the one given. Name who was "
                    + "there from the plan, or leave planned_presentation_id out."
            )
        }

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
            outcomes: observed.outcomes,
            words: observed.words,
            masteredIDs: observed.masteredIDs,
            notRecorded: named.filter { $0.id.map(observed.notRecorded.contains) ?? false },
            flow: observed.flow,
            together: arguments["follow_up_together"]?.boolValue == true
        )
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
        let nextLessonQueued: Bool
        /// The receipt's account of the regive guard, empty unless a purpose
        /// was given.
        let repeatNote: String
        /// One line per child still practicing an earlier lesson in the sequence.
        let warnings: [String]
    }

    /// What one call reads once and every filing in it shares.
    private struct FilingReads {
        /// Every lesson: the next lesson and the warnings both ask.
        let catalog: [CDLesson]
        let sequences: WorkToShowFirst.Sequences
    }

    private static func file(
        _ filings: [PresentationFiling], in modelContext: NSManagedObjectContext
    ) throws -> String {
        try refuseSharedPlans(filings)
        // The lessons, read once: the next lesson and the warnings both ask.
        let catalog = SharedRecordReads.lessons(in: modelContext)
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
        let reads = FilingReads(
            catalog: catalog, sequences: WorkToShowFirst.Sequences(lessons: catalog)
        )
        // Present again is also copied to key-value storage, which undoing the
        // rows doesn't reach: what this call added there goes if it fails.
        let presentAgain = LessonRecorder.PresentAgainCopy(LessonFlowChoices())
        let filed: [FiledPresentation]
        do {
            filed = try fileAll(order.map { filings[$0] }, index: index, reads: reads, in: modelContext)
        } catch {
            presentAgain.takeBack(presentAgain.added())
            throw error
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

    /// Files them all in one save, or none: a refusal or a failed save undoes
    /// only this call's rows.
    private static func fileAll(
        _ ordered: [PresentationFiling], index: PresentationRecordIndex, reads: FilingReads,
        in modelContext: NSManagedObjectContext
    ) throws -> [FiledPresentation] {
        try undoingOnFailure(modelContext) { modelContext in
            let filed: [FiledPresentation]
            do {
                filed = try fileInOrder(ordered, index: index, reads: reads, in: modelContext)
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
        reads: FilingReads,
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
                resolved, index: record, reads: reads, in: modelContext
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
        reads: FilingReads,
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

        // The outcomes the way Today's Given writes them (`LessonRecorder`).
        let applied = try LessonRecorder.applyOutcomes(
            assignment, lesson: filing.lesson, entries: filing.entries(for: resolved.origin),
            lessons: reads.catalog, context: modelContext
        )
        let mastered = filing.studentIDs.filter(filing.masteredIDs.contains)
        if !mastered.isEmpty {
            MasteryMarking.mark(mastered, lessonID: filing.lessonID, on: filing.presentedAt, in: modelContext)
        }
        writeFlow(filing, assignment: assignment, in: modelContext)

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
            noteCount: notes.count, firstNoteID: notes.lazy.compactMap(\.id).first,
            workCount: applied.workCount, nextLessonQueued: applied.nextLessonQueued,
            repeatNote: repeatReceipt(
                filing.purpose, conflicts: resolved.conflicts.count, of: filing.students.count
            ),
            warnings: practiceWarningLines(
                lessonID: filing.lessonID.uuidString, studentIDs: filing.studentIDs,
                sequences: reads.sequences, in: modelContext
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

        if !filing.words.isEmpty {
            let names = Dictionary((filing.students + filing.notRecorded).compactMap { student in
                student.id.map { ($0, student.fullName) }
            }, uniquingKeysWith: { first, _ in first })
            let decisions = filing.words.map { pair in
                "\(names[pair.studentID] ?? "?") — \(pair.word.rawValue.replacingOccurrences(of: "_", with: " "))"
            }
            text += " Outcomes: \(decisions.joined(separator: "; "))."
        }
        if !filing.notRecorded.isEmpty {
            text += " Not recorded, still planned: \(filing.notRecorded.map(\.fullName).joined(separator: ", "))."
        }
        if filed.workCount > 0 {
            text += " \(filed.workCount) work item(s) created."
        }
        if filed.nextLessonQueued {
            text += " The next lesson in the sequence is queued for them with no date."
        }
        return text + practiceWarningSuffix(filed.warnings)
    }
}
