// MeetingRequests.swift
// The booked meetings on the days ahead, as placement reads them (plan
// "Meetings at times"): each booking's children, its set time, and whether
// it holds its time because the child is overdue on her meeting rhythm.
// One fetch for the bookings and one for the children's last meetings.

import CoreData
import Foundation

nonisolated struct MeetingRequests: Sendable {
    /// The day's requests, by the day's start.
    var byDay: [Date: [MeetingRequest]] = [:]
    /// "Meeting with Maya S" by meeting id.
    var titles: [String: String] = [:]
    /// The children whose meeting holds time (overdue), upper-cased.
    var overdue: Set<String> = []
    /// Each booked child's standing on her rhythm, by upper-cased id.
    var statuses: [String: MeetingRhythmStatus] = [:]
    /// Overdue children already met, by the day's start (today only): they
    /// count against the day's held meetings (`MeetingPlacement.capped`).
    var alreadyHeld: [Date: Int] = [:]

    static let none = MeetingRequests()

    func requests(on day: Date, calendar: Calendar = AppCalendar.shared) -> [MeetingRequest] {
        byDay[calendar.startOfDay(for: day)] ?? []
    }

    func alreadyHeld(on day: Date, calendar: Calendar = AppCalendar.shared) -> Int {
        alreadyHeld[calendar.startOfDay(for: day)] ?? 0
    }

    /// `day` with its pinned and held meetings as stretches the guide is
    /// busy, held ones from `from` (now on today). `carried`: held meetings
    /// an earlier day had no free time left for, placed first. Returns the
    /// held meetings this day has no free time left for, for the next.
    func holding(
        on day: UpNextTimingDay, from: Int? = nil, carried: [MeetingRequest] = [],
        calendar: Calendar = AppCalendar.shared
    ) -> (day: UpNextTimingDay, leftOver: [MeetingRequest]) {
        let carriedIDs = Set(carried.map(\.id))
        let own = requests(on: day.day, calendar: calendar).filter { !carriedIDs.contains($0.id) }
        let requests = carried.map { request in
            var request = request
            request.carriedOver = true
            return request
        } + own
        guard !requests.isEmpty else { return (day, []) }
        let placed = MeetingPlacement.holds(
            requests, day: day, from: from, alreadyHeld: alreadyHeld(on: day.day, calendar: calendar)
        )
        let leftIDs = Set(placed.filter { $0.how == .nextDay }.map(\.id))
        return (
            MeetingPlacement.applying(placed, of: requests, to: day, titles: titles),
            requests.filter { leftIDs.contains($0.id) }
        )
    }
}

extension MeetingRequests {

    /// The bookings from `first` through `last` (whole days).
    @MainActor
    static func load(
        from first: Date, through last: Date, in context: NSManagedObjectContext,
        calendar: Calendar = AppCalendar.shared, now: Date = Date()
    ) -> MeetingRequests {
        let start = calendar.startOfDay(for: first)
        guard let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: last)) else {
            return .none
        }
        let request = CDFetchRequest(CDScheduledMeeting.self)
        request.predicate = NSPredicate(format: "date >= %@ AND date < %@", start as NSDate, end as NSDate)
        request.sortDescriptors = [NSSortDescriptor(keyPath: \CDScheduledMeeting.createdAt, ascending: true)]
        let bookings = context.safeFetch(request)
        guard !bookings.isEmpty else { return .none }
        return make(bookings, in: context, calendar: calendar, now: now)
    }

    /// The requests for `bookings`, read from the store once.
    @MainActor
    static func make(
        _ bookings: [CDScheduledMeeting], in context: NSManagedObjectContext, calendar: Calendar = AppCalendar.shared,
        now: Date = Date()
    ) -> MeetingRequests {
        let ids = Set(bookings.flatMap { $0.allStudentIDs.compactMap(UUID.init(uuidString:)) })
        let students = DataQueryService(context: context).fetchStudents(ids: ids)
        let names = Dictionary(
            students.compactMap { student in student.id.map { ($0, student.shortName) } },
            uniquingKeysWith: { first, _ in first }
        )
        let statuses = MeetingRhythm.statuses(for: students, in: context)
        var result = MeetingRequests()
        for (id, status) in statuses {
            let key = id.uuidString.uppercased()
            result.statuses[key] = status
            if MeetingDueBooking.holdsTime(status) { result.overdue.insert(key) }
        }
        for booking in bookings {
            guard let date = booking.date, let id = booking.id?.uuidString.uppercased() else { continue }
            let children = booking.allStudentIDs.compactMap(UUID.init(uuidString:))
            let keys = Set(children.map { $0.uuidString.uppercased() })
            // A group's sitting holds no time: only one child's own overdue meeting does.
            let holds = !booking.isGroupMeeting && !keys.isDisjoint(with: result.overdue)
            let overdueBy = holds
                ? keys.compactMap { key in result.statuses[key].map(\.overdueBy) }.max() ?? 0 : 0
            result.byDay[calendar.startOfDay(for: date), default: []].append(MeetingRequest(
                id: id, children: keys, setMinute: booking.setMinute, holdsTime: holds, overdueBy: overdueBy
            ))
            let who = children.compactMap { names[$0] }
            result.titles[id] = who.isEmpty ? "a meeting" : "Meeting with " + PresentationSessionSummary.list(who)
        }
        let today = calendar.startOfDay(for: now)
        if result.byDay[today] != nil {
            result.alreadyHeld[today] = overdueAlreadyMet(on: today, in: context, calendar: calendar)
        }
        return result
    }

    /// How many children met on `day` were overdue coming into it: the
    /// held meetings the day has already had.
    @MainActor
    static func overdueAlreadyMet(
        on day: Date, in context: NSManagedObjectContext, calendar: Calendar = AppCalendar.shared
    ) -> Int {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return 0 }
        let request = CDFetchRequest(CDStudentMeeting.self)
        request.predicate = NSPredicate(
            format: "completed == YES AND date >= %@ AND date < %@", start as NSDate, end as NSDate
        )
        let met = Set(context.safeFetch(request).compactMap { UUID(uuidString: $0.studentID) })
        guard !met.isEmpty else { return 0 }
        let before = MeetingRhythm.lastHeldMeetings(for: met, before: start, in: context)
        return DataQueryService(context: context).fetchStudents(ids: met).filter { student in
            guard let id = student.id else { return false }
            let lastHeld = before[id]
            let since = lastHeld.map {
                SchoolCalendarService.shared.schoolDaysSinceCreation(createdAt: $0, asOf: start, using: context)
            }
            let status = MeetingRhythm.status(
                lastHeld: lastHeld, schoolDaysSince: since, choice: MeetingRhythm.choice(for: student),
                isNew: MeetingRhythm.isNew(student, now: start)
            )
            return MeetingDueBooking.holdsTime(status)
        }.count
    }
}
