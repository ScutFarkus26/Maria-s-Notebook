// UpNextDoneForDay.swift
// Done for the Day from Up next's Calendar (plan "Up next as day columns"):
// the tick box on today's column asks the same question Today's Done for
// the Day does, with the same sheet (`TodayDoneForSheet`), the same move
// and Undo (`TodayDoneFor.apply`, `TodayDoneFor.undo`). Only what moves is
// read here, from the store rather than Today's halves: today's lessons not
// given or started and today's meetings, as `TodayDoneFor.moving` filters
// them. Today's level filter isn't applied: Up next plans every child.

import CoreData
import Foundation

@MainActor
enum UpNextDoneForDay {

    /// Today's Done for the Day, or nil when the list doesn't start today.
    static func proposal(
        list: UpNextRunningList, ledger: UpNextLedger, context: NSManagedObjectContext, now: Date = Date(),
        calendar: Calendar = AppCalendar.shared
    ) -> TodayDoneFor.Proposal? {
        let today = calendar.startOfDay(for: now)
        guard let first = list.days.first, calendar.isDate(first.day, inSameDayAs: today),
              let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) else { return nil }
        let nextDay = list.days.dropFirst().first.map { calendar.startOfDay(for: $0.day) }
            ?? SchoolCalendarService.shared.nextSchoolDaySync(after: today, using: context)
        let ledger = ledger.withRecords(in: context)
        let items = TodayDataFetcher.fetchLessons(day: today, nextDay: tomorrow, context: context)
            .map(AgendaItem.lesson)
            + TodayDataFetcher.fetchScheduledMeetings(day: today, nextDay: tomorrow, context: context).meetings
            .map(AgendaItem.meeting)
        let started = Set(ledger.started.keys.map { $0.uppercased() })
        let moving = TodayDoneFor.moving(.day, halves: TodayDayHalves.Split(morning: items), started: started)
        var proposal = TodayDoneFor.Proposal(
            kind: .day, today: today, nextDay: nextDay,
            nextDayName: TodayBumpDay.name(for: nextDay, today: now, calendar: calendar),
            lessons: moving.lessons, meetings: moving.meetings
        )
        proposal.currentOrder = list.rows.map(\.token)
        for plan in moving.lessons {
            let id = plan.id?.uuidString.uppercased()
            let row = list.rows.first { id != nil && $0.planID?.uppercased() == id }
            if let row { proposal.tokens[plan.objectID] = row.token }
            let name = row?.lessonName ?? plan.lesson?.name ?? "A lesson"
            let children = row?.childNames ?? names(plan.resolvedStudentIDs.map(\.uuidString), list: list)
            proposal.lessonLines[plan.objectID] = children.isEmpty ? name : "\(name) · \(children)"
        }
        for meeting in moving.meetings {
            proposal.meetingLines[meeting.objectID] = "Meeting with " + names(meeting.allStudentIDs, list: list)
        }
        proposal.doubleLines = nextMorningDoubles(proposal, list: list, context: context)
        return proposal
    }

    /// "Maya S, Theo R" from ids, by the list's names.
    private static func names(_ ids: [String], list: UpNextRunningList) -> String {
        ids.map { list.names[$0.uppercased()] ?? "A child" }.joined(separator: ", ")
    }

    /// Children who'd have two lessons the next school day's morning, as
    /// Today's sheet warns (`TodayDoneFor.doubles`).
    private static func nextMorningDoubles(
        _ proposal: TodayDoneFor.Proposal, list: UpNextRunningList, context: NSManagedObjectContext
    ) -> [String] {
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(format: "scheduledForDay == %@", proposal.nextDay as NSDate)
        let moved = Set(proposal.lessons.map(\.objectID))
        let others = context.safeFetch(request).filter { plan in
            guard !plan.isPresented, !moved.contains(plan.objectID), let at = plan.scheduledFor else { return false }
            return DayPeriod(scheduledFor: at) == .morning
        }
        let group = { (plan: CDLessonAssignment) in
            TodayDoneFor.Group(
                id: plan.objectID.uriRepresentation().absoluteString,
                lessonName: plan.lesson?.name ?? "a lesson",
                children: Set(plan.resolvedStudentIDs.map { $0.uuidString.uppercased() })
            )
        }
        var names = list.names
        for plan in proposal.lessons + others {
            for id in plan.resolvedStudentIDs.map({ $0.uuidString.uppercased() }) where names[id] == nil {
                names[id] = "A child"
            }
        }
        return TodayDoneFor.doubles(
            moving: proposal.lessons.map(group), others: others.map(group), names: names,
            when: "\(proposal.nextDayName) morning"
        ).lines
    }
}
