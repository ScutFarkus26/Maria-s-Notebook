//
//  MCPNotebookTools+PresentationObservations.swift
//  Cosmic Daybook
//
//  `record_presentation`'s `student_observations`: each child's note, the
//  inbox flag, and her outcome in the Given sheet's words (plan "Lessons
//  essentials"; the older words are aliases, `FollowUpArgument`).
//

import CoreData
import Foundation

extension MCPNotebookTools {

    /// What `student_observations` said: each child's note text, who was
    /// flagged for the inbox, and the guide's decisions.
    struct ParsedObservations {
        var bodies: [UUID: String] = [:]
        var followUpIDs: Set<UUID> = []
        var outcomes: [CaptureFollowUpPersistence.Entry] = []
        var words: [(studentID: UUID, word: FollowUpArgument)] = []
        var masteredIDs: Set<UUID> = []
        /// Not ready or absent: not recorded.
        var notRecorded: Set<UUID> = []
        /// Shaky, Needed first and why not ready (plan "Giving a lesson", step 10).
        var flow = LessonFlowChoices()
    }

    /// Parses `student_observations`, refusing an observation about a child who
    /// is not in `student_names` — that is the model mis-reading the account,
    /// not a note to file quietly against the wrong presentation.
    static func studentObservations(
        _ arguments: [String: JSONValue],
        presented studentIDs: [UUID],
        in modelContext: NSManagedObjectContext
    ) throws -> ParsedObservations {
        var parsed = ParsedObservations()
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
            let body = fields["observation"]?.stringValue?.trimmed() ?? ""
            if !body.isEmpty {
                parsed.bodies[studentID] = parsed.bodies[studentID].map { "\($0)\n\n\(body)" } ?? body
            }
            if fields["needs_follow_up"]?.boolValue == true {
                parsed.followUpIDs.insert(studentID)
            }
            try readFlow(fields, studentID: studentID, into: &parsed.flow)
            guard let raw = nonEmpty(fields["follow_up"]?.stringValue) else { continue }
            guard let argument = FollowUpArgument(rawValue: raw) else {
                let allowed = FollowUpArgument.allCases.map(\.rawValue).joined(separator: ", ")
                throw MCPToolError("follow_up must be one of \(allowed), not \"\(raw)\".")
            }
            parsed.words.append((studentID, argument))
            guard let outcome = argument.outcome else {
                parsed.notRecorded.insert(studentID)
                continue
            }
            if argument == .mastered { parsed.masteredIDs.insert(studentID) }
            // The child's own title, else the call's one "What to do" line for follow-up work.
            let detail = nonEmpty(fields["follow_up_detail"]?.stringValue)
                ?? (outcome == .followUpWork ? nonEmpty(arguments["follow_up_text"]?.stringValue) : nil)
            parsed.outcomes.append(CaptureFollowUpPersistence.Entry(
                studentID: studentID,
                observation: body,
                followUp: outcome,
                followUpDetail: detail ?? ""
            ))
        }
        // The lesson isn't recorded for them, so a note on it would have
        // nowhere to go: say so rather than drop it.
        if let unfiled = parsed.notRecorded.first(where: {
            parsed.bodies[$0] != nil || parsed.followUpIDs.contains($0)
        }), let student = modelContext.object(CDStudent.self, id: unfiled) {
            throw MCPToolError(
                "\(student.fullName) is marked not_ready or absent, so the lesson isn't recorded for her "
                    + "and her observation has nowhere to go. File it with create_observation."
            )
        }
        return parsed
    }
}
