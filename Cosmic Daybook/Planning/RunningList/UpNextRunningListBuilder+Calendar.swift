// UpNextRunningListBuilder+Calendar.swift
// What the Up next Calendar adds to the list (plan "Up next as day
// columns"): the days Done for the Day was done on (nothing more is timed on
// one), the meetings booked each day, and the names of children not on the
// line (adolescents in a group, a child with a meeting), for the Away lane
// and the meetings line.

import CoreData
import Foundation

extension UpNextRunningListBuilder {

    /// The days shown that Done for the Day was done on.
    static func doneDays(
        _ ledger: UpNextLedger, on days: [UpNextTimingDay], calendar: Calendar
    ) -> [Date: [UpNextToken]] {
        ledger.daysDone.filter { done in days.contains { calendar.isDate($0.day, inSameDayAs: done.key) } }
    }

    /// The minute today is timed from: now; noon once Done for the Morning
    /// (`morningOver`); clean-up once Done for the Day, so nothing more is
    /// timed on it (`dayDone`).
    static func startMinute(
        now: Date, ledger: UpNextLedger, days: [UpNextTimingDay], calendar: Calendar
    ) -> Int {
        let today = calendar.startOfDay(for: now)
        let clock = ledger.earliestMinute(minute(of: now, calendar: calendar), on: today)
        return ledger.dayDone(on: today) ? max(clock, days.first?.cleanUp ?? clock) : clock
    }

    /// `list` with each day's booked meetings and every name the Calendar shows.
    @MainActor
    static func withMeetingsAndNames(
        _ list: UpNextRunningList, days: [UpNextTimingDay], names: [String: String],
        context: NSManagedObjectContext, calendar: Calendar
    ) -> UpNextRunningList {
        var list = list
        list.meetings = bookedMeetings(days, in: context, calendar: calendar)
        let others = groupNames(days, meetings: list.meetings, known: names, context: context)
        list.names = names.merging(others) { first, _ in first }
        return list
    }

    /// The children with a meeting booked on each of `days`, for the
    /// Calendar's meetings line: every booking, at a time or not.
    @MainActor
    private static func bookedMeetings(
        _ days: [UpNextTimingDay], in context: NSManagedObjectContext, calendar: Calendar
    ) -> [Date: [String]] {
        guard let first = days.first?.day, let last = days.last?.day else { return [:] }
        let requests = MeetingRequests.load(from: first, through: last, in: context, calendar: calendar)
        var result: [Date: [String]] = [:]
        for day in days {
            var seen = Set<String>()
            let children = requests.requests(on: day.day, calendar: calendar)
                .flatMap { $0.children.sorted() }
                .filter { seen.insert($0).inserted }
            if !children.isEmpty { result[calendar.startOfDay(for: day.day)] = children }
        }
        return result
    }

    /// The names of children in the days' groups (Kodesh, Book Club) and
    /// booked meetings who aren't on the line, such as adolescents,
    /// for the Calendar's Away lane and meetings line.
    @MainActor
    private static func groupNames(
        _ days: [UpNextTimingDay], meetings: [Date: [String]], known: [String: String], context: NSManagedObjectContext
    ) -> [String: String] {
        let missing = Set(days.flatMap(\.childrenBusy).flatMap(\.children) + meetings.values.flatMap { $0 })
            .subtracting(known.keys)
        guard !missing.isEmpty else { return [:] }
        var found: [String: String] = [:]
        for student in DataQueryService(context: context).fetchAllStudents(excludeWithdrawn: false) {
            guard let id = student.id?.uuidString.uppercased(), missing.contains(id) else { continue }
            found[id] = student.shortName
        }
        return found
    }
}
