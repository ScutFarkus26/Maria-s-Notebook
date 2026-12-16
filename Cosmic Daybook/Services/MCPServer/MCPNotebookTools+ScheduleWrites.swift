//
//  MCPNotebookTools+ScheduleWrites.swift
//  Cosmic Daybook
//
//  Putting a lesson on the calendar and moving it.
//
//  Writes go through PresentationFactory and the assignment's own
//  schedule/unschedule helpers — the same paths the planner and the calendar's
//  drag-to-reschedule use — so a plan made over MCP is completed rather than
//  duplicated when record_presentation files it later.
//

import CoreData
import Foundation

extension MCPNotebookTools {

    // MARK: - Scheduling a Presentation

    static func schedulePresentationTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "schedule_presentation",
            title: "Schedule Presentation",
            description: "Plan a lesson to be given to one or more students on a day; it appears on the "
                + "calendar and record_presentation completes it later rather than duplicating it. If "
                + "the same lesson is already planned for exactly these students, that plan is moved to "
                + "the new day instead of a second being created. Without a time a new plan takes its place "
                + "in the morning half of that day, and a moved plan keeps any time already set on it; "
                + "pass time to set a start time, or time \"none\" to take one off. Refuses a day school is "
                + "out, and refuses when any named child already has the lesson on record unless "
                + "purpose says why she is having it again. The reply names any of the children who are "
                + "with another teacher during the lesson (a set time is taken as 30 minutes long) or, "
                + "for a lesson with no time, in that half of the day, and any child who then has two or "
                + "more lessons in one half of the day (unless an Up next exception allows it), with the "
                + "lessons and times; it never refuses for either. It "
                + "also names any child still practicing an earlier lesson in the sequence, and moves "
                + "that practice's earliest check-in to the school day before the lesson when none "
                + "falls by then (a due-date check never moves).",
            inputSchema: [
                "type": "object",
                "properties": [
                    "lesson": [
                        "type": "string",
                        "description": "The lesson to plan: a lesson id from find_lessons, or its exact name"
                    ],
                    "student_names": [
                        "type": "array",
                        "items": ["type": "string"],
                        "minItems": 1,
                        "description": "The students it will be given to: first names, full names, nicknames, or ids"
                    ],
                    "date": [
                        "type": "string",
                        "description": "The day to schedule it for, YYYY-MM-DD"
                    ],
                    "time": [
                        "type": "string",
                        "description": .string("Optional start time, HH:MM (24-hour, in the school's local "
                            + "time zone), e.g. \"10:30\" or \"09:00\", before clean-up; a set time stays with "
                            + "the lesson "
                            + "until it is changed or removed. \"none\" takes a set time off. Omit and the "
                            + "lesson takes its place in the morning half of that day (a moved plan keeps "
                            + "its set time), which is how presentations are normally planned — an order "
                            + "within a half, not a timetable.")
                    ],
                    "purpose": repeatPurposeProperty
                ],
                "required": ["lesson", "student_names", "date"]
            ],
            annotations: .write,
            handler: { arguments in
                try undoingOnFailure(context()) { try schedulePresentation(arguments: arguments, in: $0) }
            }
        )
    }

    private static func schedulePresentation(
        arguments: [String: JSONValue], in modelContext: NSManagedObjectContext
    ) throws -> String {
        let lesson = try givableLesson(arguments, toBe: "scheduled", in: modelContext)
        guard let lessonID = lesson.id else {
            throw MCPToolError("\"\(lesson.name)\" has no saved identifier and cannot be scheduled.")
        }
        let names = stringArrayArgument(arguments, "student_names")
        guard !names.isEmpty else { throw MCPToolError("At least one student name is required.") }
        let students = try names.map { try resolveStudentReference($0, in: modelContext) }.uniqueByID
        try requireEnrolledToSchedule(students)
        let studentIDs = students.compactMap(\.id)
        guard studentIDs.count == students.count else {
            throw MCPToolError("A matched student record has no identifier.")
        }
        guard let day = try dayArgument(arguments, "date") else {
            throw MCPToolError("A date is required, formatted YYYY-MM-DD.")
        }
        let time = try timeArgument(arguments, "time")
        try requireSchoolDay(day, in: modelContext)
        try requireBeforeCleanUp(time, on: day, in: modelContext)

        let purpose = try RepeatPurpose.argument(arguments)
        let index = PresentationRecordIndex(lessonIDs: [lessonID.uuidString], in: modelContext)
        let conflicts = try explainedConflicts(
            lesson: lesson, students: students, on: day, purpose: purpose, index: index
        )

        let existing = plannedAssignment(
            lessonID: lessonID, studentIDs: Set(studentIDs), in: modelContext
        )
        let assignment = existing
            ?? PresentationFactory.makeDraft(lesson: lesson, students: students, context: modelContext)
        schedule(assignment, onDay: day, at: time)
        // The plan answers any matching year-plan intention, which moves to
        // its day, as on every screen (domain-logic review R17).
        let promoted = YearPlanPromotionService.promoteMatchingEntries(
            into: assignment, scheduledFor: day, context: modelContext
        )
        if let purpose {
            recordRepeatIntent(
                RepeatIntent(
                    purpose: purpose, conflicts: conflicts,
                    lessonID: lessonID.uuidString, index: index
                ),
                draft: assignment, plannedOn: day, in: modelContext
            )
        }
        let practice = followPractice(on: assignment, warningAbout: studentIDs, in: modelContext)

        guard modelContext.safeSave() else {
            throw MCPToolError("The presentation could not be scheduled.")
        }

        let who = students.map(\.fullName).joined(separator: ", ") + " on \(dayString(day))"
        return (existing == nil ? "Scheduled" : "Moved the existing plan for")
            + " [presentation id=\(assignment.id?.uuidString ?? "unknown")] \(lesson.name) — \(who)"
            + "\(timeSuffix(assignment))\(repeatReceipt(purpose, conflicts: conflicts.count, of: students.count))"
            + "\(promotionReceipt(promoted))."
            + scheduleWarnings(for: assignment, in: modelContext) + practice
    }

    /// " (1 year-plan entry promoted into it)", or nothing.
    private static func promotionReceipt(_ promoted: Int) -> String {
        promoted == 0 ? "" : " (\(promoted) year-plan entr\(promoted == 1 ? "y" : "ies") promoted into it)"
    }

    /// The named children the record already covers — refusing the call when
    /// the caller has not said why the lesson is coming round again for them.
    private static func explainedConflicts(
        lesson: CDLesson,
        students: [CDStudent],
        on day: Date,
        purpose: RepeatPurpose?,
        index: PresentationRecordIndex
    ) throws -> [RepeatConflict] {
        let conflicts = repeatConflicts(
            lessonID: lesson.id?.uuidString ?? "", students: students, before: day, index: index
        )
        guard conflicts.isEmpty || purpose != nil else {
            throw refuseRepeat(
                tool: "schedule_presentation", lesson: lesson, conflicts: conflicts, of: students.count
            )
        }
        return conflicts
    }

    /// The same calendar `schedule_for_range` consults, so a plan is refused on
    /// exactly the days that tool reports as not in session — and in the words
    /// `schedule_meeting` refuses them.
    private static func requireSchoolDay(_ day: Date, in modelContext: NSManagedObjectContext) throws {
        guard SchoolCalendarService.shared.isNonSchoolDaySync(day, using: modelContext) else { return }
        throw MCPToolError(
            "School is not in session on \(dayString(day)) (\(weekdayName(day))); "
                + "nothing was scheduled. Choose a school day."
        )
    }

    // MARK: - Time of Day

    /// Puts the plan on a day. With a time, at that start time, written the
    /// way the card's time picker writes one (`DayHalfPlanner.settingTime`), so
    /// 09:00 and 14:00 stick. With `remove` ("none"), on that day with no time,
    /// in the half the set time was in (or the half an untimed plan already
    /// had; the morning for a plan not yet on any day),
    /// as the card's Remove Time leaves it. With no `time` at all, a time already set on the plan goes with
    /// it to the new day, and a plan without one takes its place in the
    /// morning half, which is what the in-app planner does (plan "Lesson
    /// times on cards", decision 5).
    private static func schedule(_ assignment: CDLessonAssignment, onDay day: Date, at time: TimeArgument?) {
        let calendar = AppCalendar.shared
        switch time {
        case .at(let clock):
            let moment = DayHalfPlanner.settingTime(hour: clock.hour, minute: clock.minute, on: day, using: calendar)
            assignment.schedule(for: moment, using: calendar)
        case .remove?:
            if let kept = DayHalfPlanner.keptTime(of: assignment.scheduledFor, using: calendar) {
                let untimed = DayHalfPlanner.removingTime(from: kept, using: calendar)
                assignment.schedule(for: DayHalfPlanner.rebasing(untimed, onto: day, using: calendar), using: calendar)
            } else if let current = assignment.scheduledFor {
                // No time to take off: the plan keeps its half on the new day,
                // at the end of that half's hand order.
                let half = DayPeriod(scheduledFor: current, using: calendar)
                let slot = DayHalfPlanner.slot(DayHalfPlanner.lastSlotRank, in: half, on: day, using: calendar)
                assignment.schedule(for: slot, using: calendar)
            } else {
                assignment.schedule(onDay: day, using: calendar)
            }
        case nil:
            assignment.schedule(onDay: day, keepingTimeUsing: calendar)
        }
    }

    /// " at 10:30", or " in the morning" — the receipt names when the plan
    /// landed, so a caller who passed a time can see it took, and one who did
    /// not can see which half of the day the lesson went into.
    private static func timeSuffix(_ assignment: CDLessonAssignment) -> String {
        whenText(assignment.scheduledFor)
    }

    struct TimeOfDay: Equatable {
        let hour: Int
        let minute: Int
    }

    /// A `time:` argument: a start time to set, or `none` to take one off.
    enum TimeArgument: Equatable {
        case at(TimeOfDay)
        case remove
    }

    /// Parses an optional HH:MM (24-hour) argument in the device's time zone —
    /// the school's, on the guide's Mac — or the word "none". Throws on
    /// anything else, since a silently ignored time would put a lesson in the
    /// wrong slot.
    static func timeArgument(_ arguments: [String: JSONValue], _ key: String) throws -> TimeArgument? {
        guard let text = arguments[key]?.stringValue?.trimmed(), !text.isEmpty else { return nil }
        if text.lowercased() == "none" { return .remove }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2,
              parts[0].count <= 2, parts[1].count == 2,
              let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0...23).contains(hour), (0...59).contains(minute)
        else {
            throw MCPToolError("\(key) must be formatted HH:MM (24-hour) or \"none\", got \"\(text)\".")
        }
        return .at(TimeOfDay(hour: hour, minute: minute))
    }

    /// Refuses a start at or after `day`'s clean-up: every lesson starts
    /// before it (Danny, 2026-12-16: "3:15 is too late").
    static func requireBeforeCleanUp(
        _ time: TimeArgument?, on day: Date, in modelContext: NSManagedObjectContext
    ) throws {
        guard case let .at(clock)? = time else { return }
        let calendar = AppCalendar.shared
        let cleanUp = UpNextLedger.synced.withRecords(in: modelContext)
            .dayTimes(on: calendar.startOfDay(for: day)).cleanUp
        guard clock.hour * 60 + clock.minute >= cleanUp else { return }
        throw MCPToolError(
            "Lessons start before clean-up, which is at \(UpNextRulesWords.clock(cleanUp)) that day. "
                + "Pick an earlier time."
        )
    }

    /// A plan for this lesson and exactly these students that has not been given
    /// yet. Matching the full student set (not a subset) keeps a group plan from
    /// being silently rewritten when the guide schedules the lesson for one child.
    private static func plannedAssignment(
        lessonID: UUID, studentIDs: Set<UUID>, in modelContext: NSManagedObjectContext
    ) -> CDLessonAssignment? {
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(format: "lessonID == %@", lessonID.uuidString)
        return modelContext.safeFetch(request)
            .filter { !$0.isPresented && Set($0.resolvedStudentIDs) == studentIDs }
            .sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }
            .first
    }

    // MARK: - Rescheduling

    static func reschedulePresentationTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "reschedule_presentation",
            title: "Reschedule Presentation",
            description: "Move a planned presentation to another day or time, or take it off the "
                + "calendar entirely (it returns to the planning list rather than being deleted). "
                + "Pass date alone to move it to that day (a start time already set on it goes with it; "
                + "without one it takes its place in the morning half), date and time to place it at a "
                + "time, or time alone to set a time on the day it already has; time \"none\" takes a set "
                + "time off, leaving the lesson in the same half of its day. Like schedule_presentation, "
                + "the reply names any children who are with another teacher then, and any child who would "
                + "have two lessons in one half of the day. Presentations "
                + "already given cannot be rescheduled — correct those with record_presentation.",
            inputSchema: [
                "type": "object",
                "properties": [
                    "presentation_id": [
                        "type": "string",
                        "description": "The presentation's id, as returned by schedule_for_range"
                    ],
                    "date": [
                        "type": "string",
                        "description": .string("The new day, YYYY-MM-DD. Omit when unscheduling, or when only "
                            + "the time is changing.")
                    ],
                    "time": [
                        "type": "string",
                        "description": .string("Optional start time, HH:MM (24-hour, in the school's local "
                            + "time zone), before clean-up, or \"none\" to take a set time off. Without it a "
                            + "moved "
                            + "presentation keeps any start time already set on it, and one without a time "
                            + "lands in the morning half of its new day.")
                    ],
                    "unschedule": [
                        "type": "boolean",
                        "description": "Take the presentation off the calendar, back to the planning list"
                    ]
                ],
                "required": ["presentation_id"]
            ],
            annotations: .idempotentWrite,
            handler: { arguments in
                try undoingOnFailure(context()) { try reschedulePresentation(arguments: arguments, in: $0) }
            }
        )
    }

    private static func reschedulePresentation(
        arguments: [String: JSONValue], in modelContext: NSManagedObjectContext
    ) throws -> String {
        let reference = try requireString(arguments, "presentation_id")
        guard let id = UUID(uuidString: reference) else {
            throw MCPToolError("presentation_id must be a uuid, got \"\(reference)\".")
        }
        let repository = PresentationRepository(context: modelContext)
        guard let assignment = repository.fetchLessonAssignment(id: id) else {
            throw MCPToolError("No presentation with id \(reference) was found.")
        }
        guard !assignment.isPresented else {
            throw MCPToolError(
                "That presentation has already been given, so it has no place on the calendar to move."
            )
        }

        let title = nonEmpty(assignment.lessonTitleSnapshot)
            ?? assignment.lesson?.name ?? "The presentation"
        let unschedule = arguments["unschedule"]?.boolValue ?? false
        let day = try dayArgument(arguments, "date")
        let time = try timeArgument(arguments, "time")

        let outcome: String
        if unschedule {
            assignment.unschedule()
            outcome = "\(title) is off the calendar and back in the planning list."
        } else if let day {
            try requireSchoolDay(day, in: modelContext)
            try requireBeforeCleanUp(time, on: day, in: modelContext)
            schedule(assignment, onDay: day, at: time)
            outcome = "\(title) is now scheduled for \(dayString(day))\(timeSuffix(assignment))."
        } else if let time {
            // A time on its own keeps the day the plan already has.
            guard let current = assignment.scheduledFor else {
                throw MCPToolError(
                    "That presentation is not on the calendar, so a time alone has no day to go with. "
                        + "Pass a date as well."
                )
            }
            try requireBeforeCleanUp(time, on: current, in: modelContext)
            if time == .remove {
                // Taking the time off keeps the lesson in its half, at the end
                // of the hand order there, as the card's Remove Time does.
                assignment.removeTime(using: AppCalendar.shared)
            } else {
                schedule(assignment, onDay: current, at: time)
            }
            outcome = "\(title) stays on \(dayString(current)), now\(timeSuffix(assignment))."
        } else {
            throw MCPToolError("Pass a new date and/or time, or unschedule: true to take it off the calendar.")
        }
        moveYearPlanEntries(with: assignment, in: modelContext)
        // Only a new day brings practice forward; a time alone keeps the day.
        let practice = unschedule || day == nil
            ? "" : followPractice(on: assignment, warningAbout: [], in: modelContext)

        guard modelContext.safeSave() else {
            throw MCPToolError("The presentation could not be rescheduled.")
        }
        return "[presentation id=\(id.uuidString)] \(outcome)"
            + (unschedule ? "" : scheduleWarnings(for: assignment, in: modelContext)) + practice
    }

    /// The year-plan entries promoted into a moved plan go with it, as on a
    /// calendar drag (bug hunt 2026-11-03 #20).
    private static func moveYearPlanEntries(
        with assignment: CDLessonAssignment, in modelContext: NSManagedObjectContext
    ) {
        guard let moved = assignment.scheduledFor, let assignmentID = assignment.id?.uuidString else { return }
        // The day only: a year-plan entry has no time, and a clock time
        // stored there would come back as a set time if it is promoted again.
        YearPlanPromotionService.moveEntries(
            promotedInto: assignmentID, to: AppCalendar.startOfDay(moved), context: modelContext
        )
    }
}
