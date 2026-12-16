// MeetingPlacement.swift
// Where the day's meetings go (plan "Meetings at times"). Pure and
// `nonisolated`, like the timing rule it sits beside: the caller passes the
// day, the lessons' times and the minute to start from.
//
// Every meeting lasts `MeetingSettings.lengthMinutes` (10). Three kinds:
// - Pinned (a set time): it stays at its time, whatever else is there.
// - Held (no set time, the child overdue on her meeting rhythm): before the
//   lessons are timed it takes the next free stretch from now (today) or the
//   day's start, ahead of the other unset meetings, most overdue first, and
//   the timing rule plans lessons around it (Danny, 2026-12-13: "once a child
//   is overdue, her meeting holds 10 minutes and lessons fit around it", then
//   "an overdue child should be scheduled the next available time"). If its
//   time passes unmet it moves to the next free stretch by itself; only a
//   pinned time turns amber, and not an overdue child's: hers is let go
//   and held again from now (`releasingPassedPins`). No free stretch left on the day: it is the
//   first meeting of the next school day (`nextDay`). At most
//   `heldPerDay` (3) hold time on a day (Danny, 2026-12-15: 22 overdue at
//   once held the whole day and Up next planned no lessons); the others wait
//   in a gap like any other meeting, and the next day holds the next three.
// - In a gap (no set time, not overdue): after the lessons are timed, the
//   first free stretch from now (today) or the day's start, before clean-up.
//   It never pushes a lesson. No stretch: "No free time today".
//
// Free means the guide is free (no class block such as lunch, recess or
// quiet time, no turn of his in another room or the adolescents' room, no
// lesson, no other meeting) and every child in it is free (not away in a
// group or leaving early, not absent). Pinned and held meetings reach the
// timing rule as stretches the guide is busy (`UpNextBusy.meetingID` marks
// them), so Today reads back the same minutes the lessons were planned around.

import Foundation

/// One meeting to place.
nonisolated struct MeetingRequest: Sendable, Hashable {
    /// The booking's id (upper-cased UUID).
    let id: String
    /// Upper-cased child IDs.
    var children: Set<String>
    /// Its set time, minutes after midnight; nil when it's placed.
    var setMinute: Int?
    /// Overdue on her rhythm: holds its time before lessons are timed.
    var holdsTime = false
    /// How far past her rhythm she is (`MeetingRhythmStatus.overdueBy`):
    /// the most overdue is placed first.
    var overdueBy = 0
    /// Held over from an earlier day with no free time left: first of all.
    var carriedOver = false
}

/// Where one meeting goes.
nonisolated struct PlacedMeeting: Sendable, Hashable {
    enum How: Sendable, Hashable {
        /// At its set time.
        case pinned
        /// Held ahead of the lessons (overdue).
        case held
        /// In a free gap.
        case gap
        /// No free stretch before clean-up.
        case noRoom
        /// Held, but no free stretch left on the day: the first meeting of
        /// the next school day.
        case nextDay
        /// A child in it is absent, or the guide is out.
        case away
    }

    let id: String
    /// Minutes after midnight; nil when it has no place today.
    var start: Int?
    var how: How

    var end: Int? { start.map { $0 + MeetingPlacement.length } }
}

/// A lesson's stretch, as placement reads it.
nonisolated struct PlacementLesson: Sendable, Hashable {
    var start: Int
    var end: Int
    /// Upper-cased child IDs.
    var children: Set<String>
}

nonisolated enum MeetingPlacement {

    static var length: Int { MeetingSettings.lengthMinutes }

    /// The most overdue meetings that hold time on one day.
    static let heldPerDay = 3

    /// `requests` with only the first `heldPerDay` held ones still holding
    /// time (carried over first, then the most overdue); the rest go into
    /// gaps, so a backlog of overdue children can't fill the day.
    ///
    /// - `alreadyHeld`: overdue children already met that day. Their bookings
    ///   are gone once met, so without it every three met let the next three
    ///   hold time and the backlog filled the day after all (bug hunt
    ///   2026-12-15).
    /// - `day`: when given, a request for an absent child (or on a day the
    ///   guide is out) takes no place in the three.
    static func capped(
        _ requests: [MeetingRequest], alreadyHeld: Int = 0, day: UpNextTimingDay? = nil
    ) -> [MeetingRequest] {
        let present = heldInOrder(requests).filter { request in
            guard let day else { return true }
            return !day.guideIsOut && request.children.isDisjoint(with: day.absent)
        }
        let keep = Set(present.prefix(max(0, heldPerDay - alreadyHeld)).map(\.id))
        return requests.map { request in
            var request = request
            if request.holdsTime, !keep.contains(request.id) { request.holdsTime = false }
            return request
        }
    }

    /// Step one, before lessons are timed: the pinned meetings at their
    /// times and the held ones in the next free stretches from `from` (now on
    /// today; nil for another day, from the day's start), most overdue first.
    /// Pinned first, so a held one steps around them.
    static func holds(
        _ requests: [MeetingRequest], day: UpNextTimingDay, from: Int? = nil, alreadyHeld: Int = 0
    ) -> [PlacedMeeting] {
        let requests = capped(releasingPassedPins(requests, from: from), alreadyHeld: alreadyHeld, day: day)
        var placed: [PlacedMeeting] = []
        for request in requests {
            guard let minute = request.setMinute else { continue }
            placed.append(PlacedMeeting(id: request.id, start: minute, how: .pinned))
        }
        let context = Context(day: day, lessons: [], requests: requests)
        for request in heldInOrder(requests) {
            placed.append(place(request, in: context, placed: placed, from: from, as: .held))
        }
        return placed
    }

    /// `requests` with an overdue child's pinned time that passed unmet
    /// (it ended by `from`, now on today) let go: she holds time again from
    /// now, as a held meeting, like one that was never pinned (Danny,
    /// 2026-12-13: "an overdue child should be scheduled the next available
    /// time"; seen 2026-12-16, a meeting pinned at 8:45 still sat there at
    /// 1:21 with "no free time left today" while the afternoon was planned
    /// over her). It counts toward `heldPerDay` like any held one. A meeting
    /// that isn't overdue keeps its passed pin and turns amber.
    static func releasingPassedPins(_ requests: [MeetingRequest], from: Int?) -> [MeetingRequest] {
        guard let from else { return requests }
        return requests.map { request in
            guard request.holdsTime, let minute = request.setMinute, minute + length <= from else { return request }
            var released = request
            released.setMinute = nil
            return released
        }
    }

    /// The held requests (no set time, overdue) in the order they're
    /// placed: one carried over from an earlier day first, then the most
    /// overdue, then as given.
    static func heldInOrder(_ requests: [MeetingRequest]) -> [MeetingRequest] {
        requests.enumerated()
            .filter { $0.element.setMinute == nil && $0.element.holdsTime }
            .sorted { lhs, rhs in
                let left = lhs.element, right = rhs.element
                if left.carriedOver != right.carriedOver { return left.carriedOver }
                if left.overdueBy != right.overdueBy { return left.overdueBy > right.overdueBy }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    /// `day` with its pinned and held meetings as stretches the guide is
    /// busy, for the timing rule.
    /// `titles`: "Meeting with Maya S" by meeting id, for the notes and
    /// the Calendar; "a meeting" without.
    static func applying(
        _ placed: [PlacedMeeting], of requests: [MeetingRequest], to day: UpNextTimingDay,
        titles: [String: String] = [:]
    ) -> UpNextTimingDay {
        var day = day
        let byID = Dictionary(requests.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for meeting in placed {
            // The guide's stretch keeps everyone's lessons out of it, hers
            // included; a child stretch would draw in the Calendar's groups lane.
            guard let start = meeting.start, byID[meeting.id] != nil,
                  meeting.how == .pinned || meeting.how == .held else { continue }
            day.guideBusy.append(UpNextBusy(
                start: start, end: start + length, title: titles[meeting.id] ?? "a meeting", meetingID: meeting.id
            ))
        }
        return day
    }

    /// The pinned and held meetings a timed day already carries (`applying`).
    static func held(in day: UpNextTimingDay) -> [String: Int] {
        var result: [String: Int] = [:]
        for busy in day.guideBusy {
            guard let id = busy.meetingID else { continue }
            result[id] = busy.start
        }
        return result
    }

    /// Step two, after lessons are timed: every meeting placed. Pinned ones
    /// keep their times; held ones keep the minutes `day` already carries
    /// unless that time has passed (then, or when it carries none, the next
    /// free stretch from `from`, most overdue first); the rest go into free
    /// gaps from `from`, one after another so two never share a stretch.
    ///
    /// - `day`: the day as the timing rule read it, with `applying` done when
    ///   the meetings were fed in.
    /// - `lessons`: the day's lessons with their times.
    /// - `from`: now on today; nil for another day.
    static func place(
        _ requests: [MeetingRequest], day: UpNextTimingDay, lessons: [PlacementLesson], from: Int?,
        alreadyHeld: Int = 0
    ) -> [PlacedMeeting] {
        let requests = capped(releasingPassedPins(requests, from: from), alreadyHeld: alreadyHeld, day: day)
        let known = held(in: day)
        // The day without the meetings' own stretches: they're tracked here.
        var bare = day
        bare.guideBusy.removeAll { $0.meetingID != nil }
        let context = Context(day: bare, lessons: lessons, requests: requests)
        var placed: [PlacedMeeting] = []
        for request in requests {
            guard let minute = request.setMinute else { continue }
            placed.append(PlacedMeeting(id: request.id, start: minute, how: .pinned))
        }
        // Held times still ahead (or under way) stay; the rest are placed
        // again after them, so a moved one never takes another's stretch.
        let held = heldInOrder(requests)
        var moving: [MeetingRequest] = []
        for request in held {
            if let minute = known[request.id], minute + length > (from ?? .min) {
                placed.append(PlacedMeeting(id: request.id, start: minute, how: .held))
            } else {
                moving.append(request)
            }
        }
        for request in moving {
            placed.append(place(request, in: context, placed: placed, from: from, as: .held))
        }
        for request in requests where request.setMinute == nil && !request.holdsTime {
            placed.append(place(request, in: context, placed: placed, from: from, as: .gap))
        }
        let order = Dictionary(requests.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        return placed.sorted { (order[$0.id] ?? 0) < (order[$1.id] ?? 0) }
    }

    /// The first free start for `children` at or after `from` (or the day's
    /// start) on `day`, around `busy`: the lessons and the meetings placed
    /// so far, each keeping the guide busy.
    static func firstFree(
        for children: Set<String>, day: UpNextTimingDay, busy: [PlacementLesson], from: Int?
    ) -> Int? {
        var start = max(day.start, from ?? day.start)
        for _ in 0..<500 {
            let end = start + length
            guard end <= day.cleanUp else { return nil }
            guard let clash = firstClash(children: children, day: day, busy: busy, span: start..<end)
            else { return start }
            start = max(clash, start + 1)
        }
        return nil
    }

    /// Free starts for one child on a day, for the booking sheet's chips:
    /// the first free stretch, then the first free one in each later hour,
    /// at most `limit`.
    static func freeStarts(
        for children: Set<String>, day: UpNextTimingDay, busy: [PlacementLesson], from: Int?, limit: Int = 4
    ) -> [Int] {
        guard !day.guideIsOut, children.isDisjoint(with: day.absent) else { return [] }
        var result: [Int] = []
        var cursor = from
        while result.count < limit, let start = firstFree(for: children, day: day, busy: busy, from: cursor) {
            result.append(start)
            // The next chip waits for the next hour.
            cursor = (start / 60 + 1) * 60
        }
        return result
    }

    // MARK: - Private

    /// What every placement on one day reads.
    private struct Context {
        let day: UpNextTimingDay
        let lessons: [PlacementLesson]
        let requests: [MeetingRequest]
    }

    private static func place(
        _ request: MeetingRequest, in context: Context, placed: [PlacedMeeting], from: Int?,
        as how: PlacedMeeting.How
    ) -> PlacedMeeting {
        let day = context.day
        guard !day.guideIsOut, request.children.isDisjoint(with: day.absent) else {
            return PlacedMeeting(id: request.id, start: nil, how: .away)
        }
        let byID = Dictionary(
            context.requests.map { ($0.id, $0.children) }, uniquingKeysWith: { first, _ in first }
        )
        let taken = placed.compactMap { meeting -> PlacementLesson? in
            guard let start = meeting.start else { return nil }
            return PlacementLesson(start: start, end: start + length, children: byID[meeting.id] ?? [])
        }
        guard let start = firstFree(for: request.children, day: day, busy: context.lessons + taken, from: from)
        else { return PlacedMeeting(id: request.id, start: nil, how: how == .held ? .nextDay : .noRoom) }
        return PlacedMeeting(id: request.id, start: start, how: how)
    }

    /// The end of the stretch that ends first among those in the way, or nil
    /// when the guide and the children are all free through `span`. Every
    /// lesson and meeting in `busy` keeps the guide busy.
    private static func firstClash(
        children: Set<String>, day: UpNextTimingDay, busy: [PlacementLesson], span: Range<Int>
    ) -> Int? {
        var ends: [Int] = []
        for block in day.classBlocks + day.guideBusy + day.lessonWindows
        where block.overlaps(start: span.lowerBound, end: span.upperBound) {
            ends.append(block.end)
        }
        for away in day.childrenBusy
        where !away.children.isDisjoint(with: children) && away.overlaps(start: span.lowerBound, end: span.upperBound) {
            ends.append(away.end)
        }
        for stretch in busy where stretch.end > stretch.start && stretch.start < span.upperBound
            && stretch.end > span.lowerBound {
            ends.append(stretch.end)
        }
        return ends.min()
    }
}

/// Which due children Up next books for a meeting (Danny, 2026-12-13: "Book
/// due, overdue holds time"). Pure: the caller reads the statuses.
nonisolated enum MeetingDueBooking {

    /// One child as the rule reads her.
    struct Child: Sendable, Equatable {
        let id: UUID
        var status: MeetingRhythmStatus
        var isAbsent = false
        /// She has a booking on this day or later (her own or a group's).
        var hasBookingAhead = false
    }

    /// The children to book today, in the order given: due, meetings on for
    /// her, here, and not booked already. A booking left on an earlier day
    /// she wasn't met on doesn't count: booking her again moves it to today
    /// (`MeetingScheduler.bookMeeting` keeps one booking a child).
    static func toBook(_ children: [Child]) -> [UUID] {
        children
            .filter { $0.status.isDue && $0.status.rhythmDays != nil && !$0.isAbsent && !$0.hasBookingAhead }
            .map(\.id)
    }

    /// Whether her meeting holds its time ahead of the lessons.
    static func holdsTime(_ status: MeetingRhythmStatus?) -> Bool {
        status.map(MeetingRhythm.isOverdue) ?? false
    }
}
