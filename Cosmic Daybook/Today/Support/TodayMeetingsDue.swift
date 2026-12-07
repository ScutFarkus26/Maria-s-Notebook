// TodayMeetingsDue.swift
// Today's "Due for a meeting" line (plan "Meeting rhythm and work chart"):
// the two or three enrolled children most past their meeting rhythm, leaving
// out anyone absent today or already booked for a meeting today.

import CoreData
import Foundation

enum TodayMeetingsDue {
    /// One child on the line.
    struct Child: Identifiable, Hashable {
        let id: UUID
        let name: String
        /// "12 school days ago · every 2 weeks", "Not met yet this year".
        let detail: String
    }

    /// How many the line names, at most.
    static let limit = 3

    /// The children the day's bookings name, who are left off the line.
    static func booked(_ meetings: [CDScheduledMeeting]) -> Set<UUID> {
        Set(meetings.flatMap { $0.allStudentIDs.compactMap { UUID(uuidString: $0) } })
    }

    /// The children due, most overdue first, in roster (first-name) order on ties.
    @MainActor
    static func children(
        roster: [CDStudent],
        levelFilter: LevelFilter,
        excluding: Set<UUID>,
        now: Date = Date(),
        context: NSManagedObjectContext
    ) -> [Child] {
        let shown = roster
            .filter { levelFilter.matches($0.level) }
            .sorted { $0.firstName.localizedStandardCompare($1.firstName) == .orderedAscending }
        // Only the children with a rhythm on can be due; skip the store
        // reads for the rest.
        let candidates = shown.filter { MeetingRhythm.days(for: $0, now: now) != nil }
        guard !candidates.isEmpty else { return [] }
        let statuses = MeetingRhythm.statuses(for: candidates, now: now, in: context)
        let ids = MeetingRhythm.mostOverdue(
            candidates.compactMap(\.id), statuses: statuses, excluding: excluding, limit: limit
        )
        let byID = Dictionary(
            candidates.compactMap { student in student.id.map { ($0, student) } },
            uniquingKeysWith: { first, _ in first }
        )
        return ids.compactMap { id in
            guard let student = byID[id], let status = statuses[id] else { return nil }
            return Child(id: id, name: student.shortName, detail: MeetingRhythmText.dueLine(status))
        }
    }
}
