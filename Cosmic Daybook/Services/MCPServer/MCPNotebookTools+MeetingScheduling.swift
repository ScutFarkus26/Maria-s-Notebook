//
//  MCPNotebookTools+MeetingScheduling.swift
//  Cosmic Daybook
//
//  Booking a student conference that has not happened yet.
//
//  A booking is a CDScheduledMeeting — the record scheduled_meetings reads
//  and the Today agenda shows — written through MeetingScheduler, the path the
//  meetings tab's date picker takes. create_meeting_entry completes it when
//  the meeting is filed, so a conference booked here moves from scheduled to
//  held instead of leaving a stranded booking beside the entry.
//

import CoreData
import Foundation

extension MCPNotebookTools {

    // MARK: - Schedule Meeting

    static func scheduleMeetingTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "schedule_meeting",
            title: "Schedule Meeting",
            description: "Book a student conference that has not happened yet. It shows in schedule_for_range "
                + "with view: \"meetings\" and on the Today agenda, and create_meeting_entry completes it rather than "
                + "duplicating it. A student holds one booking at a time: booking another day moves the "
                + "existing one. A day school is not in session is refused, and so is a child who has left. "
                + "A meeting lasts 10 minutes. Without a time, Today puts it in a free gap; with one it is "
                + "pinned there and Up next plans the day's lessons around it.",
            inputSchema: [
                "type": "object",
                "properties": [
                    "student": [
                        "type": "string",
                        "description": .string("The student to meet with: a name or nickname, or a "
                            + "student id from list_students")
                    ],
                    "date": [
                        "type": "string",
                        "description": "The day to meet, YYYY-MM-DD; must be a school day"
                    ],
                    "time": [
                        "type": "string",
                        "description": .string("Optional start time, 24-hour HH:MM (\"10:40\", \"13:15\"). Leave "
                            + "out to let Today place it in a free gap; \"none\" clears a time already set")
                    ],
                    "purpose": [
                        "type": "string",
                        "description": "What the meeting is about, in a phrase"
                    ],
                    "work_id": [
                        "type": "string",
                        "description": "A work item to review in the meeting, by id from student_record (work)"
                    ]
                ],
                "required": ["student", "date"]
            ],
            annotations: .write,
            handler: { arguments in
                try undoingOnFailure(context()) { try scheduleMeeting(arguments: arguments, in: $0) }
            }
        )
    }

    private static func scheduleMeeting(
        arguments: [String: JSONValue], in modelContext: NSManagedObjectContext
    ) throws -> String {
        let student = try resolveStudentReference(requireString(arguments, "student"), in: modelContext)
        guard let studentID = student.id else {
            throw MCPToolError("That student record has no identifier.")
        }
        // Names resolve against every student on file; a child who has left
        // gets no conference booked on the Today agenda.
        try requireEnrolledForPresentation([student], tool: "schedule_meeting", action: "booked for a meeting")
        guard let day = try dayArgument(arguments, "date") else {
            throw MCPToolError("A date is required, formatted YYYY-MM-DD.")
        }
        // The same calendar schedule_for_range consults, so a booking is
        // refused on exactly the days that tool reports as not in session.
        guard !SchoolCalendarService.shared.isNonSchoolDaySync(day, using: modelContext) else {
            throw MCPToolError(
                "School is not in session on \(dayString(day)) (\(weekdayName(day))); "
                    + "nothing was booked. Choose a school day."
            )
        }
        let purpose = nonEmpty(arguments["purpose"]?.stringValue)
        let work = try nonEmpty(arguments["work_id"]?.stringValue)
            .map { try resolveWork($0, in: modelContext) }

        let timeText = nonEmpty(arguments["time"]?.stringValue)
        let minute = try timeText.flatMap { try meetingMinute($0) }
        var booking = MeetingScheduler.bookMeeting(
            studentID: studentID,
            date: day,
            minute: minute,
            purpose: purpose,
            workID: work?.id,
            context: modelContext
        )
        // "none" takes a set time off, so Today places the meeting again.
        if timeText?.lowercased() == "none", booking.meeting.setMinute != nil {
            booking.meeting.setTime(minute: nil)
            if booking.outcome == .unchanged { booking.outcome = .retimed }
        }
        guard modelContext.safeSave() else {
            throw MCPToolError("The meeting could not be booked.")
        }
        return receipt(for: booking, student: student, day: day, in: modelContext)
    }

    private static func receipt(
        for booking: (meeting: CDScheduledMeeting, outcome: MeetingScheduler.BookingOutcome),
        student: CDStudent,
        day: Date,
        in modelContext: NSManagedObjectContext
    ) -> String {
        let tag = "[scheduledMeeting id=\(booking.meeting.id?.uuidString ?? "unknown")]"
        var details: [String] = []
        if let purpose = nonEmpty(booking.meeting.purpose) {
            details.append(purpose)
        }
        if let title = workTitle(forID: booking.meeting.workID, in: modelContext) {
            details.append("about \(title)")
        }
        details.append(booking.meeting.setMinute.map { "at \(MeetingTime.words($0)), pinned" }
            ?? "no set time: Today places it in a free gap")
        let suffix = details.isEmpty ? "" : " (\(details.joined(separator: "; ")))"

        switch booking.outcome {
        case .created:
            return "Booked \(tag) with \(student.fullName) on \(dayString(day))\(suffix)."
        case .unchanged:
            return "\(student.fullName) was already booked for \(dayString(day)); \(tag) stands\(suffix)."
        case .retimed:
            return "Changed the time of \(tag) with \(student.fullName) on \(dayString(day))\(suffix)."
        case .moved(let from):
            return "\(student.fullName) holds one booking at a time, so \(tag) was moved from "
                + "\(dayString(from)) to \(dayString(day)) rather than a second one made\(suffix)."
        }
    }

    /// "10:40", "13:15", "9:05" as minutes after midnight; nil for "none".
    static func meetingMinute(_ text: String) throws -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces).lowercased()
        if trimmed == "none" { return nil }
        let parts = trimmed.split(separator: ":")
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0..<24).contains(hour), (0..<60).contains(minute), hour * 60 + minute > 0
        else {
            throw MCPToolError("time must be 24-hour HH:MM, such as \"10:40\" or \"13:15\", or \"none\".")
        }
        return hour * 60 + minute
    }
}
