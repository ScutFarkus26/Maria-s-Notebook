// TodayMeetingTimes.swift
// The day's meeting times on Today (plan "Meetings at times"): where each
// booked meeting goes, from Up next's running list when it times the day
// (the lessons' times, and the pinned and held meetings it planned them
// around), else from the day's Schedules alone. Worked out on every reload;
// nothing is saved, so a reload never writes.

import CoreData
import Foundation

struct TodayMeetingTimes {
    /// Where each booking goes, by its id.
    var placed: [UUID: PlacedMeeting] = [:]
    /// Each lesson's stretch on the day, by its plan's id, when known.
    var lessonSpans: [UUID: Range<Int>] = [:]
    /// The day's plans that Up next's running list has no room for on it
    /// (pushed past clean-up), by plan id: "No room today" on Today.
    var lessonsNoRoom: Set<UUID> = []
    /// The day's plans the running list moved to another day for a child
    /// rather than for time (a second lesson in the half, a special case,
    /// away the rest of the day), by plan id: the line saying so ("Up next
    /// moves it to Thursday: Maya S already has a lesson this afternoon").
    /// Before 2026-12-16 these just said "PM".
    var lessonsMovedOff: [UUID: String] = [:]
    /// Whether the running list times the day: Today's untimed lessons show
    /// their estimated start ("~2:10") only then.
    var timesLessons = false
    /// For a pinned meeting whose time has passed unmet: the next free
    /// stretch for her today, by booking id.
    var nextFree: [UUID: Int] = [:]
    /// Each booked child's standing on her rhythm, by id.
    var statuses: [UUID: MeetingRhythmStatus] = [:]
    /// The day's start, for a meeting dragged to the top of the morning.
    var dayStart = 8 * 60 + 45

    static let empty = TodayMeetingTimes()

    func minute(of meeting: CDScheduledMeeting) -> Int? {
        meeting.id.flatMap { placed[$0]?.start }
    }

    /// The minute a row on Today starts, when known: a lesson's, a meeting's,
    /// or the time a held meeting was met.
    func minute(of item: AgendaItem, calendar: Calendar = AppCalendar.shared) -> Int? {
        switch item {
        case .lesson(let assignment):
            return assignment.id.flatMap { lessonSpans[$0]?.lowerBound }
        case .meeting(let meeting):
            return minute(of: meeting)
        case .metMeeting(let met):
            return met.date.map { calendar.component(.hour, from: $0) * 60 + calendar.component(.minute, from: $0) }
        default:
            return nil
        }
    }

    /// The minute a row ends, when known.
    func end(of item: AgendaItem, calendar: Calendar = AppCalendar.shared) -> Int? {
        if case .lesson(let assignment) = item { return assignment.id.flatMap { lessonSpans[$0]?.upperBound } }
        return minute(of: item, calendar: calendar).map { $0 + MeetingPlacement.length }
    }
}

extension TodayMeetingTimes {

    /// What `make` reads.
    struct Input {
        let day: Date
        /// Every booking on the day, under any level filter: one hidden by
        /// the filter still takes the guide's time.
        let meetings: [CDScheduledMeeting]
        /// The day's lessons on Today, for set times the list doesn't time.
        let lessons: [CDLessonAssignment]
        /// Up next's running list from its last refresh.
        let list: UpNextRunningList
        let ledger: UpNextLedger
        var now = Date()
    }

    /// The day's meeting times.
    @MainActor
    static func make(
        _ input: Input, in context: NSManagedObjectContext, calendar: Calendar = AppCalendar.shared
    ) -> TodayMeetingTimes {
        let dayIndex = input.list.days.firstIndex { calendar.isDate($0.day, inSameDayAs: input.day) }
        // The lessons' times stand without meetings too: before 2026-12-16 a
        // day with none read no estimates, and every untimed lesson said "PM".
        guard !input.meetings.isEmpty else {
            var lessonsOnly = TodayMeetingTimes()
            if let dayIndex { lessonsOnly.dayStart = input.list.days[dayIndex].start }
            _ = lessonsOnly.readLessons(input, dayIndex: dayIndex, calendar: calendar)
            return lessonsOnly
        }
        let requests = MeetingRequests.make(input.meetings, in: context, calendar: calendar, now: input.now)
        guard let timing = dayIndex.map({ input.list.days[$0] })
            ?? fallbackDay(input.day, ledger: input.ledger, context: context)
        else { return .empty }

        var result = TodayMeetingTimes()
        result.dayStart = timing.start
        let busy = result.readLessons(input, dayIndex: dayIndex, calendar: calendar)
        let dayRequests = requests.requests(on: input.day, calendar: calendar)
        // Done for the Morning: nothing is placed before noon (`morningOver`).
        let doneFor = input.ledger.withRecords(in: context)
        let from = MeetingTime.nowMinute(on: input.day, now: input.now, calendar: calendar)
            .map { doneFor.earliestMinute($0, on: input.day) }
        let placed = MeetingPlacement.place(
            dayRequests, day: timing, lessons: busy, from: from,
            alreadyHeld: requests.alreadyHeld(on: input.day, calendar: calendar)
        )
        for meeting in placed {
            guard let id = UUID(uuidString: meeting.id) else { continue }
            result.placed[id] = meeting
        }
        for (key, status) in requests.statuses {
            if let id = UUID(uuidString: key) { result.statuses[id] = status }
        }
        if let from {
            result.findNextFree(dayRequests, placed: placed, day: timing, busy: busy, from: from)
        }
        return result
    }

    /// The lessons that take the guide's time: the running list's on the
    /// day, then Today's set times the list doesn't time. Notes each plan's
    /// stretch in `lessonSpans`.
    private mutating func readLessons(_ input: Input, dayIndex: Int?, calendar: Calendar) -> [PlacementLesson] {
        var busy: [PlacementLesson] = []
        if let dayIndex {
            timesLessons = true
            for row in input.list.rows(onDay: dayIndex) {
                busy.append(PlacementLesson(start: row.timed.start, end: row.timed.end, children: Set(row.children)))
                if let plan = row.planID.flatMap(UUID.init(uuidString:)) {
                    lessonSpans[plan] = row.timed.start..<row.timed.end
                }
            }
            let onDay = Set(input.lessons.compactMap(\.id))
            for row in input.list.rows where !row.isGiven && row.timed.dayIndex != dayIndex {
                guard let plan = row.planID.flatMap(UUID.init(uuidString:)), onDay.contains(plan) else { continue }
                let why = row.timed.skipped[dayIndex] ?? row.timed.why
                if Self.isNoRoom(why) {
                    lessonsNoRoom.insert(plan)
                } else {
                    let lands = row.timed.dayIndex.flatMap { input.list.days.indices.contains($0) ? $0 : nil }
                    lessonsMovedOff[plan] = Self.movedOffLine(
                        why, landsOn: lands.map { input.list.days[$0].day }, today: input.day,
                        names: input.list.names, calendar: calendar
                    )
                }
            }
        }
        for lesson in input.lessons {
            guard let id = lesson.id, lessonSpans[id] == nil, !lesson.isPresented,
                  let start = lesson.setTimeMinute(using: calendar) else { continue }
            let length = input.ledger.lessonLengths[lesson.resolvedLessonID.uuidString.uppercased()]
                ?? input.ledger.standardLength
            lessonSpans[id] = start..<(start + length)
            busy.append(PlacementLesson(
                start: start, end: start + length,
                children: Set(lesson.resolvedStudentIDs.map { $0.uuidString.uppercased() })
            ))
        }
        return busy
    }

    /// Whether a lesson pushed off its day was pushed for want of time,
    /// rather than for a child (absent, away, a second lesson in the half),
    /// a move, a special case or the other class's time.
    nonisolated static func isNoRoom(_ why: UpNextTimedItem.Why?) -> Bool {
        switch why {
        case .absent, .awayRestOfDay, .moved, .twiceInHalf, .specialCase, .waitsForOtherClassTime: false
        case .none, .noRoom, .steppedPast, .movedUp: true
        }
    }

    /// "Up next moves it to Thursday: Maya S already has a lesson this
    /// afternoon", for a lesson moved off its day for a child; nil for one
    /// moved for an absence (the row says so already), at Start, or to wait
    /// for the other class's time.
    static func movedOffLine(
        _ why: UpNextTimedItem.Why?, landsOn day: Date?, today: Date, names: [String: String], calendar: Calendar
    ) -> String? {
        guard let why else { return nil }
        switch why {
        case .twiceInHalf, .specialCase, .awayRestOfDay: break
        default: return nil
        }
        let reason = UpNextRunningWords.reason(why, names: names)
        guard let day else { return "Not today: " + reason }
        let name = UpNextRunningWords.dayName(day, today: today, calendar: calendar)
        return "Up next moves it to \(name == "Tomorrow" ? "tomorrow" : name): \(reason)"
    }

    /// For each pinned meeting whose time has passed unmet: the next free
    /// stretch for her from `from`.
    private mutating func findNextFree(
        _ requests: [MeetingRequest], placed: [PlacedMeeting], day: UpNextTimingDay, busy: [PlacementLesson],
        from: Int
    ) {
        var bare = day
        bare.guideBusy.removeAll { $0.meetingID != nil }
        for request in requests {
            // Only a pinned time can pass: a held one has already moved on.
            guard request.setMinute != nil, let id = UUID(uuidString: request.id), let start = self.placed[id]?.start,
                  start + MeetingPlacement.length <= from else { continue }
            let others = placed.compactMap { meeting -> PlacementLesson? in
                guard meeting.id != request.id, let other = meeting.start else { return nil }
                return PlacementLesson(start: other, end: other + MeetingPlacement.length, children: [])
            }
            nextFree[id] = MeetingPlacement.firstFree(for: request.children, day: bare, busy: busy + others, from: from)
        }
    }

    /// The day from Schedules alone, when Up next's list doesn't reach it.
    @MainActor
    private static func fallbackDay(
        _ day: Date, ledger: UpNextLedger, context: NSManagedObjectContext
    ) -> UpNextTimingDay? {
        UpNextTimingDays.days(from: day, count: 1, searchDays: 0, ledger: ledger, in: context)
            .first { AppCalendar.shared.isDate($0.day, inSameDayAs: day) }
    }

    /// Free starts for a child on a day, for the booking sheets' time chips:
    /// around the running list's lessons that day and the day's other
    /// meetings. Empty when the day can't be read.
    @MainActor
    static func freeStarts(
        for studentID: UUID, on day: Date, list: UpNextRunningList, ledger: UpNextLedger,
        in context: NSManagedObjectContext, now: Date = Date(), calendar: Calendar = AppCalendar.shared
    ) -> [Int] {
        let dayIndex = list.days.firstIndex { calendar.isDate($0.day, inSameDayAs: day) }
        guard var timing = dayIndex.map({ list.days[$0] }) ?? fallbackDay(day, ledger: ledger, context: context)
        else { return [] }
        var busy: [PlacementLesson] = dayIndex.map { index in
            list.rows(onDay: index).map {
                PlacementLesson(start: $0.timed.start, end: $0.timed.end, children: Set($0.children))
            }
        } ?? []
        // Her own booking doesn't stand in her way.
        let key = studentID.uuidString.uppercased()
        let start = calendar.startOfDay(for: day)
        if let end = calendar.date(byAdding: .day, value: 1, to: start) {
            let request = CDFetchRequest(CDScheduledMeeting.self)
            request.predicate = NSPredicate(format: "date >= %@ AND date < %@", start as NSDate, end as NSDate)
            let others = context.safeFetch(request).filter { !$0.allStudentIDs.contains { $0.uppercased() == key } }
            let ids = Set(others.compactMap { $0.id?.uuidString.uppercased() })
            timing.guideBusy.removeAll { busy in busy.meetingID.map { !ids.contains($0) } ?? false }
            let booked = MeetingRequests.make(others, in: context, calendar: calendar, now: now)
            let requests = booked.requests(on: day)
            let from = MeetingTime.nowMinute(on: day, now: now, calendar: calendar)
            for meeting in MeetingPlacement.place(
                requests, day: timing, lessons: busy, from: from,
                alreadyHeld: booked.alreadyHeld(on: day, calendar: calendar)
            ) {
                guard let minute = meeting.start else { continue }
                busy.append(PlacementLesson(start: minute, end: minute + MeetingPlacement.length, children: []))
            }
            timing.guideBusy.removeAll { $0.meetingID != nil }
        }
        let from = MeetingTime.nowMinute(on: day, now: now, calendar: calendar)
            .map { ledger.withRecords(in: context).earliestMinute($0, on: day) }
        return MeetingPlacement.freeStarts(for: [key], day: timing, busy: busy, from: from)
    }
}
