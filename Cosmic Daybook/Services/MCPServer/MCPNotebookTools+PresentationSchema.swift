//
//  MCPNotebookTools+PresentationSchema.swift
//  Cosmic Daybook
//
//  The argument shape of record_presentation — one presentation's fields,
//  reused verbatim for each item of the `presentations` batch — and the
//  follow_up vocabulary mapped onto the capture review's own outcomes.
//

import Foundation

extension MCPNotebookTools {

    static let recordPresentationSchema: JSONValue = {
        var properties = presentationProperties
        properties["presentations"] = [
            "type": "array",
            "description": .string("Several presentations in one call, each with the fields above "
                + "(lesson, planned_presentation_id, student_names, date, purpose, group_observation, "
                + "student_observations, follow_up_text, follow_up_together)"),
            "items": [
                "type": "object",
                "properties": JSONValue.object(presentationProperties).withoutDescriptions,
                "required": ["student_names"]
            ]
        ]
        return .object(["type": "object", "properties": .object(properties)])
    }()

    /// The fields one presentation takes, shared by the single form and each
    /// item of `presentations`.
    private static let presentationProperties: [String: JSONValue] = [
        "lesson": [
            "type": "string",
            "description": .string("The lesson presented: a lesson id from find_lessons, or its exact name. "
                + "May be left out when planned_presentation_id is given.")
        ],
        "planned_presentation_id": [
            "type": "string",
            "description": .string("The plan this giving completes, as schedule_for_range lists it. The "
                + "record takes that plan over: children named here who weren't on it are added (someone "
                + "who joined), and children on it who aren't named stay planned on it, on its day.")
        ],
        "student_names": [
            "type": "array",
            "items": ["type": "string"],
            "minItems": 1,
            "description": "The students the lesson was given to: first names, full names, or nicknames"
        ],
        "date": [
            "type": "string",
            "description": "The day it was presented, YYYY-MM-DD (default today)"
        ],
        "purpose": repeatPurposeProperty,
        "follow_up_text": [
            "type": "string",
            "description": .string("What to do, for every child whose follow_up is follow_up: the title of "
                + "each one's follow-up work item, one line for all of them, as the Given sheet's "
                + "\"What to do\" line. A child's own follow_up_detail wins. Left out, the work is called "
                + "\"Follow up: <lesson>\".")
        ],
        "follow_up_together": [
            "type": "boolean",
            "description": .string("The children whose follow_up is follow_up do it together: their "
                + "follow-up work is one piece of work, linked across them")
        ],
        "group_observation": [
            "type": "string",
            "description": .string("What happened in the presentation as a whole — "
                + "the part that is about the group, not one child")
        ],
        "student_observations": [
            "type": "array",
            "description": "What the guide noticed about individual children, and what they decided next",
            "items": [
                "type": "object",
                "properties": [
                    "student": [
                        "type": "string",
                        "description": "One of the students named in student_names"
                    ],
                    "observation": [
                        "type": "string",
                        "description": "The observation, as the guide phrased it (optional)"
                    ],
                    "follow_up": [
                        "type": "string",
                        "enum": .array(FollowUpArgument.allCases.map { .string($0.rawValue) }),
                        "description": .string("This child's outcome, in the words of the app's Given sheet: "
                            + "had_it (the default for a child with none: recorded, ready for the next lesson), "
                            + "practising (recorded, one practice work item with no due date or check-in), "
                            + "follow_up (recorded, one follow-up work item with no due date or check-in, "
                            + "titled from follow_up_detail or follow_up_text), "
                            + "mastered (recorded and marked mastered), not_ready or absent (not recorded: "
                            + "she stays planned for it). Practising and follow_up are one or the other. "
                            + "Older words still work: practice = practising, "
                            + "ready_for_next_lesson = had_it, follow_up_work = follow_up, "
                            + "re_present (back on her planning list), "
                            + "continue_observing (flags the observation for the follow-up inbox). Everyone "
                            + "recorded is ready for the next lesson in the sequence, which is queued for "
                            + "them with no date.")
                    ],
                    "follow_up_detail": [
                        "type": "string",
                        "description": .string("For practising or follow_up: the work's title, if the "
                            + "guide named one (for follow_up it wins over follow_up_text)")
                    ],
                    "needs_follow_up": [
                        "type": "boolean",
                        "description": "Flag this observation for the follow-up inbox (same as continue_observing)"
                    ],
                    "understanding": [
                        "type": "string",
                        "enum": ["got_it", "shaky"],
                        "description": .string("For a child who took part: got_it (the default) or shaky. "
                            + "Shaky shows on the next lesson's ready check and in her next meeting")
                    ],
                    "needed_first": [
                        "type": "boolean",
                        "description": .string("Her practice or follow-up work must be done before her next "
                            + "lesson in the strand (due the school day before it)")
                    ],
                    "not_ready_reason": [
                        "type": "string",
                        "enum": ["more_practice", "more_support", "present_again"],
                        "description": .string("For not_ready: more_practice (a practice item, needed first; "
                            + "the lesson is tried again once it's done), more_support (a note, and the "
                            + "lesson planned again two school days on), present_again (the same lesson "
                            + "goes back into Up next)")
                    ]
                ],
                "required": ["student"]
            ]
        ]
    ]

    /// The `follow_up` argument's vocabulary: the Given sheet's words
    /// (plan "Lessons essentials") and the older capture-review words, kept
    /// as aliases.
    enum FollowUpArgument: String, CaseIterable {
        case hadIt = "had_it"
        case practising
        case followUp = "follow_up"
        case mastered
        case notReady = "not_ready"
        case absent
        case practice
        case followUpWork = "follow_up_work"
        case rePresent = "re_present"
        case readyForNextLesson = "ready_for_next_lesson"
        case continueObserving = "continue_observing"

        /// The decision written for a recorded child; nil for one who is not
        /// recorded (not ready, absent).
        var outcome: CaptureFollowUp? {
            switch self {
            case .hadIt, .mastered, .readyForNextLesson: return .readyForNextLesson
            case .practising, .practice: return .practice
            case .followUp, .followUpWork: return .followUpWork
            case .rePresent: return .represent
            case .continueObserving: return .continueObserving
            case .notReady, .absent: return nil
            }
        }
    }
}
