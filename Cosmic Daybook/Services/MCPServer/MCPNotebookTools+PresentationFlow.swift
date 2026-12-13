//
//  MCPNotebookTools+PresentationFlow.swift
//  Cosmic Daybook
//
//  `record_presentation`'s answers from the "How did it go?" sheet (plan
//  "Giving a lesson", step 10): each child's understanding (got_it or
//  shaky), needed_first on her work, and not_ready_reason; and the call's
//  follow_up_together. The rest of the sheet was already here: the group
//  note is group_observation, a note about one child her observation, her
//  own work line follow_up_detail, and a child who joined is any child in
//  student_names who wasn't on the plan. Written by `LessonRecorder`'s own
//  flow steps, as the sheet writes them.
//

import CoreData
import Foundation

extension MCPNotebookTools {

    /// The per-child fields, read into `flow`.
    static func readFlow(
        _ fields: [String: JSONValue], studentID: UUID, into flow: inout LessonFlowChoices
    ) throws {
        if let raw = nonEmpty(fields["understanding"]?.stringValue) {
            switch raw {
            case "got_it": flow.understanding[studentID] = .gotIt
            case "shaky": flow.understanding[studentID] = .shaky
            default: throw MCPToolError("understanding must be got_it or shaky, not \"\(raw)\".")
            }
        }
        if fields["needed_first"]?.boolValue == true {
            flow.neededFirstPractice.insert(studentID)
            flow.neededFirstFollowUp.insert(studentID)
        }
        if let raw = nonEmpty(fields["not_ready_reason"]?.stringValue) {
            guard let reason = notReadyReasons[raw] else {
                let allowed = notReadyReasons.keys.sorted().joined(separator: ", ")
                throw MCPToolError("not_ready_reason must be one of \(allowed), not \"\(raw)\".")
            }
            flow.notReadyWhy[studentID] = reason
        }
    }

    static let notReadyReasons: [String: NotReadyReason] = [
        "more_practice": .morePractice, "more_support": .moreSupport, "present_again": .presentAgain
    ]

    /// Writes the flow answers for one filed presentation, unsaved: Shaky,
    /// Needed first and together for the recorded children, and each Not
    /// ready reason against the plan she stays on.
    static func writeFlow(
        _ filing: PresentationFiling, assignment: CDLessonAssignment, in context: NSManagedObjectContext
    ) {
        var flow = filing.flow
        if filing.together {
            let followingUp = filing.outcomes.filter { $0.followUp == .followUpWork }.map(\.studentID)
            if followingUp.count > 1 { flow.together = Set(followingUp) }
        }
        LessonRecorder.applyFlow(
            flow, assignment: assignment, recorded: filing.studentIDs, on: filing.presentedAt, context: context
        )
        LessonRecorder.applyNotReady(
            flow, notReady: Set(filing.notRecorded.compactMap(\.id)), lesson: filing.lesson,
            on: filing.presentedAt, given: assignment, context: context
        )
    }
}
