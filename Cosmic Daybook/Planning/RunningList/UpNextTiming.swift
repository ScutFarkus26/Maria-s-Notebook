//
//  UpNextTiming.swift
//  Cosmic Daybook
//
//  The timing rule of Up next's running list (plan "Up next running list",
//  step 2): the list, in order, and the school days ahead in; a start and an
//  end for each lesson out. Pure and `nonisolated`: no store, no clock (the
//  caller passes `now`), so every device works the same times out from the
//  same list and nothing is saved or synced.
//
//  The rule:
//  - A day runs from its start (8:45) to clean-up (3:15): every lesson
//    starts before clean-up (Danny, 2026-12-16: "3:15 is too late"). Today
//    starts no earlier than now. A lesson whose set time is clean-up or
//    later isn't placed at it: it has no room that day and goes on to the
//    next, its time left as Danny set it.
//  - Given lessons sit where they happened. A started lesson holds every
//    lesson after it until Given: at least its length, longer while it runs on.
//  - The guide gives one lesson at a time, in list order. A lesson steps past
//    the class's blocks (lunch, recess, quiet time, specials), the guide's own
//    turns, and any stretch one of its children is away (a Kodesh group,
//    leaving early): the whole group moves.
//  - The adolescents' lessons go into the guide's turn in the adolescent
//    room first (`lessonWindows`), in list order, while they fit; each one
//    placed there is then a stretch the guide is busy. One that doesn't fit
//    flows on like any other lesson, and the turn's time left over is free.
//  - With the Merged classes add-on on (`otherClassOnlyInWindows`), the
//    other class's lessons go only into the teacher's times with them, which
//    the day's lessons for them share evenly (rounded down to 5 minutes, no
//    longer than a lesson's own length).
//    One that doesn't fit waits for the next time with them: it never flows
//    on into the rest of the day, and nothing moves it up into a gap. The
//    whole time is theirs: no other lesson is given in it.
//  - No child has two lessons in one half of the day (noon divides them):
//    a lesson that would give her a second morning one waits for the
//    afternoon, and one that would give her a second afternoon one goes to
//    the next day. Lessons pinned, given or started stay where they are
//    (Danny confirms a pin that gives a child two; the day check warns).
//    A whole-class lesson takes its time but counts as nobody's lesson in
//    its half (Danny, 2026-12-16: small groups still fit the afternoon).
//  - A group with a child absent that day, or moved off the day at Start,
//    goes to the next school day; the others carry on. So does one a
//    special case keeps off the day (only in, not on), and one it keeps to
//    the afternoon waits for it, as above (`UpNextTimingItem.limits`).
//  - The first lesson that doesn't fit before clean-up ends the day. It and
//    everything after it go to the next school day, first.
//  - When the next lesson waits only because one of its children is away
//    (a Kodesh group), the earliest later lesson whose children are all free
//    and that fits in the gap, before its own blocks, moves up into it; then
//    the next, while room is left. The waiting lesson still starts the moment
//    its group is back: a lesson moves up only if it ends by then. A pinned
//    lesson is never moved up. The list order itself doesn't change.
//

import Foundation

/// A stretch of a day someone is busy, in minutes after midnight.
nonisolated struct UpNextBusy: Sendable, Hashable {
    var start: Int
    var end: Int
    /// "Lunch", "Kodesh", "Morah Devora's group": for the quiet notes.
    var title: String
    /// Upper-cased child IDs; empty for the whole class or the guide.
    var children: Set<String> = []
    /// The booked meeting this stretch stands for (plan "Meetings at
    /// times"): a pinned meeting, or an overdue child's held one.
    var meetingID: String?

    func overlaps(start lessonStart: Int, end lessonEnd: Int) -> Bool {
        end > start && lessonStart < end && lessonEnd > start
    }
}

/// One school day the list may run into.
nonisolated struct UpNextTimingDay: Sendable, Hashable {
    let day: Date
    /// Minutes after midnight the first lesson may start.
    var start: Int
    /// Clean-up: every lesson starts before this minute.
    var cleanUp: Int
    /// The whole class is busy (lunch, recess, quiet time, specials).
    var classBlocks: [UpNextBusy] = []
    /// The guide is busy (his turns in another room).
    var guideBusy: [UpNextBusy] = []
    /// The guide's turns in the adolescent room: lessons with one of
    /// `children` go into them first; time they leave is free for the rest.
    var lessonWindows: [UpNextBusy] = []
    /// The guide is out all day: no lessons.
    var guideIsOut = false
    /// The other class (Merged classes add-on, upper-cased IDs): a lesson
    /// with one of them is given only in `lessonWindows`.
    var otherClassChildren: Set<String> = []
    /// Whether the other class's lessons go only into the windows and the
    /// windows are theirs alone (the add-on is on).
    var otherClassOnlyInWindows = false
    /// Children away for a stretch: a co-teacher's group, leaving early.
    var childrenBusy: [UpNextBusy] = []
    /// Children absent all day (upper-cased IDs).
    var absent: Set<String> = []
    /// At most one lesson a child in each half (Settings › Up next › How it plans, step 5).
    var onePerHalf = true
    /// Children an exception lets have two lessons in one half that day, by
    /// the half it allows (upper-cased IDs).
    var mayDoubleUp: [ScheduleDayHalf: Set<String>] = [:]
}

/// One lesson on the list, as the rule reads it.
nonisolated struct UpNextTimingItem: Sendable, Hashable {
    enum State: Sendable, Hashable {
        /// Not started yet.
        case open
        /// Started today at this minute, not given yet.
        case started(minute: Int)
        /// Given today: from `start` (when it was started, if it was) to `end`.
        case given(start: Int?, end: Int)
    }

    let id: String
    /// Upper-cased child IDs.
    var children: Set<String>
    /// Minutes.
    var length: Int
    var state: State = .open
    /// Days the group was moved off (start of day).
    var movedOff: Set<Date> = []
    /// Pinned to its place: never moved up into a gap.
    var isPinned = false
    /// Special cases (plan "Up next in three layers"): day (as in
    /// `UpNextTimingDay.day`) → the half it may be given in, or not that day.
    var limits: [Date: UpNextTimingLimit] = [:]
    /// The school day it was planned for (start of day), when known: one of
    /// the other class's lessons goes into the teacher's time with them on
    /// that day or later, never an earlier one.
    var plannedDay: Date?
    /// A time Danny set on the plan (minutes after midnight): an open lesson
    /// with one is placed at it on `plannedDay`, and the guide is busy then,
    /// so other lessons and meetings step around it (bug hunt 2026-12-15).
    var setMinute: Int?
    /// A lesson for the whole class (Gasses for everyone): it takes its time
    /// but not a child's one lesson in its half, so small groups still fit
    /// that half (Danny, 2026-12-16).
    var isWholeClass = false
}

/// Where one lesson falls.
nonisolated struct UpNextTimedItem: Sendable, Hashable {
    enum Why: Sendable, Hashable {
        /// Waited for a block, a turn or a group: its title.
        case steppedPast(String)
        /// A child is absent that day.
        case absent(Set<String>)
        /// A child is away for the rest of the day (leaving early, a group
        /// that runs to clean-up): its title.
        case awayRestOfDay(String)
        /// Moved off that day at Start.
        case moved
        /// Didn't fit before clean-up.
        case noRoom
        /// Moved up into the gap an earlier lesson left while these of its
        /// children were away (`title`: "Kodesh").
        case movedUp(title: String, children: Set<String>)
        /// These of its children already have a lesson in that half of the
        /// day (at most one in the morning and one in the afternoon).
        case twiceInHalf(Set<String>, ScheduleDayHalf)
        /// A special case keeps it off the day or out of that half: its words.
        case specialCase(String)
        /// One of the other class's lessons that has no room in the
        /// teacher's time with them that day (`title`: "With the adolescents").
        case waitsForOtherClassTime(String)
    }

    let id: String
    /// Index into the days; nil when it doesn't fit in any of them.
    var dayIndex: Int?
    var start: Int = 0
    var end: Int = 0
    var state: UpNextTimingItem.State = .open
    /// Why it isn't where it would otherwise have been: the first reason on
    /// its first day, for the quiet notes.
    var why: Why?
    /// Day indexes it was pushed off before the one it landed on, and why.
    var skipped: [Int: Why] = [:]

    var isEstimate: Bool {
        if case .open = state { return true }
        return false
    }
}

nonisolated enum UpNextTiming {

    struct Result: Sendable, Hashable {
        /// The items in list order.
        var items: [UpNextTimedItem]
        /// The index in `items` of the first lesson that didn't fit on the
        /// first day: where "Today probably ends here" is drawn, below any
        /// later one that moved up into today (`items.count` when that's the
        /// last). Nil when everything fits.
        var firstDayEndsBefore: Int?

        func item(_ id: String) -> UpNextTimedItem? { items.first { $0.id == id } }

        /// The items that fall on day `index`, by start.
        func items(onDay index: Int) -> [UpNextTimedItem] {
            items.filter { $0.dayIndex == index }.sorted { $0.start < $1.start }
        }
    }

    /// The most a lesson waits on one day for room (a safety stop: a day is
    /// only so long, and every step moves forward).
    private static let maxSteps = 200

    /// Works out the times. `days` are the school days from today on, in
    /// order (today first, when today is a school day); `nowMinute` is now on
    /// the first day, or nil when the first day isn't today.
    static func schedule(
        _ list: [UpNextTimingItem], days: [UpNextTimingDay], nowMinute: Int?
    ) -> Result {
        var results = list.map { UpNextTimedItem(id: $0.id, state: $0.state) }
        guard !days.isEmpty else { return Result(items: results, firstDayEndsBefore: nil) }
        var days = days
        // A set time at or after clean-up has no room that day: the lesson
        // flows on from the next day, as one that didn't fit does.
        var list = list
        let late = lateSetTimes(list, days: days)
        for (index, dayIndex) in late {
            list[index].setMinute = nil
            list[index].movedOff.insert(days[dayIndex].day)
        }
        let setTimes = placeSetTimes(list, days: &days, into: &results)
        var cursors = days.map(\.start)
        // Lessons given or started today hold the rest until they end; with
        // nothing started, the day runs from now.
        let held = placeFixed(list, firstDay: days[0], nowMinute: nowMinute, into: &results)
        cursors[0] = max(cursors[0], nowMinute ?? cursors[0], held)
        var ends = placeOpen(list, days: days, cursors: &cursors, skipping: setTimes, into: &results)
        // A lesson that moved up into a gap today is given today, though the
        // list's order puts it after the one that ended the day.
        // So is one placed in the adolescents' turn (any open lesson on the
        // first day after the one that ended it got there one of those ways).
        if let end = ends, let last = results.indices.last(where: { index in
            guard index > end, !setTimes.contains(index), results[index].dayIndex == 0,
                  case .open = list[index].state else { return false }
            return true
        }) {
            ends = last + 1
        }
        for (index, dayIndex) in late {
            results[index].skipped[dayIndex] = .noRoom
            if results[index].why == .moved { results[index].why = .noRoom }
        }
        return Result(items: results, firstDayEndsBefore: ends)
    }

    /// Open lessons whose set time is at or after clean-up on their planned
    /// day, by their place in `list`: that day's index in `days`.
    private static func lateSetTimes(_ list: [UpNextTimingItem], days: [UpNextTimingDay]) -> [Int: Int] {
        var late: [Int: Int] = [:]
        for (index, item) in list.enumerated() {
            guard case .open = item.state, let minute = item.setMinute, let planned = item.plannedDay,
                  let dayIndex = days.firstIndex(where: { $0.day == planned }),
                  minute >= days[dayIndex].cleanUp else { continue }
            late[index] = dayIndex
        }
        return late
    }

    /// Places open lessons with a set time at it, on their planned day when
    /// that day is in `days`, and marks the guide busy then. Returns their
    /// places in `list`.
    private static func placeSetTimes(
        _ list: [UpNextTimingItem], days: inout [UpNextTimingDay], into results: inout [UpNextTimedItem]
    ) -> Set<Int> {
        var placed = Set<Int>()
        for (index, item) in list.enumerated() {
            guard case .open = item.state, let minute = item.setMinute, let planned = item.plannedDay,
                  let dayIndex = days.firstIndex(where: { $0.day == planned }) else { continue }
            let end = minute + max(item.length, 1)
            results[index].dayIndex = dayIndex
            results[index].start = minute
            results[index].end = end
            days[dayIndex].guideBusy.append(UpNextBusy(start: minute, end: end, title: "a lesson at its set time"))
            placed.insert(index)
        }
        return placed
    }

    /// Places the lessons given or started today where they happened, and
    /// returns the minute the rest wait for.
    private static func placeFixed(
        _ list: [UpNextTimingItem], firstDay: UpNextTimingDay, nowMinute: Int?,
        into results: inout [UpNextTimedItem]
    ) -> Int {
        var held = firstDay.start
        for (index, item) in list.enumerated() {
            let span: (Int, Int)
            switch item.state {
            case .open:
                continue
            case .given(let start, let end):
                span = (start ?? max(firstDay.start, end - item.length), end)
            case .started(let begun):
                span = (begun, max(begun + item.length, nowMinute ?? 0))
            }
            results[index].dayIndex = 0
            results[index].start = span.0
            results[index].end = span.1
            held = max(held, span.1)
        }
        return held
    }

    /// Places the open lessons day by day, in list order. Once one doesn't
    /// fit on a day, that day takes no more: it and everything after it go to
    /// the next. Returns the index of the first lesson that didn't fit on the
    /// first day.
    private static func placeOpen(
        _ list: [UpNextTimingItem], days: [UpNextTimingDay], cursors: inout [Int], skipping fixed: Set<Int> = [],
        into results: inout [UpNextTimedItem]
    ) -> Int? {
        var firstDayEndsBefore: Int?
        var waiting = list.indices.filter { index in
            guard !fixed.contains(index), case .open = list[index].state else { return false }
            return true
        }
        for dayIndex in days.indices where !waiting.isEmpty {
            let day = placeInWindows(
                list, day: days[dayIndex], at: (dayIndex, cursors[dayIndex]), waiting: &waiting, into: &results
            )
            var position = 0
            // Lessons kept out of the morning because a child already has
            // one then: tried again once the day reaches the afternoon.
            var deferred = false
            var dayEnded = false
            while position < waiting.count || (deferred && !dayEnded && cursors[dayIndex] < ScheduleDayHalf.noon) {
                if position >= waiting.count {
                    cursors[dayIndex] = ScheduleDayHalf.noon
                    (deferred, position) = (false, 0)
                    continue
                }
                let index = waiting[position]
                let item = list[index]
                if let reason = offDay(item, day: day) ?? onlyInWindows(item, day: day) {
                    results[index].skipped[dayIndex] = reason
                    position += 1
                    continue
                }
                guard var (start, stepped) = fit(item, day: day, from: cursors[dayIndex]) else {
                    // Only a lack of the class's time ends the day; a group
                    // kept out by its own children moves on alone.
                    if let away = awayRestOfDay(item, day: day, from: cursors[dayIndex]) {
                        results[index].skipped[dayIndex] = .awayRestOfDay(away)
                        position += 1
                        continue
                    }
                    results[index].skipped[dayIndex] = .noRoom
                    if dayIndex == 0 { firstDayEndsBefore = index }
                    dayEnded = true
                    break
                }
                if let kept = keptFromHalf(
                    item, start: start, day: days[dayIndex], dayIndex: dayIndex, list: list, results: results
                ) {
                    if ScheduleDayHalf(minute: start) == .morning {
                        deferred = true
                    } else {
                        results[index].skipped[dayIndex] = kept
                    }
                    position += 1
                    continue
                }
                if let gap = childrenAway(item, day: day, from: cursors[dayIndex], start: start) {
                    let filled = fillGap(
                        after: position, in: &waiting, list: list, day: day, dayIndex: dayIndex,
                        from: gap.from, until: start, why: gap.why, into: &results
                    )
                    cursors[dayIndex] = filled
                    // The gap's lessons end by `start`, so it still starts then.
                    if let refit = fit(item, day: day, from: filled) { start = refit.0; stepped = stepped ?? refit.1 }
                }
                results[index].dayIndex = dayIndex
                results[index].start = start
                results[index].end = start + item.length
                if let stepped, results[index].skipped.isEmpty { results[index].why = .steppedPast(stepped) }
                cursors[dayIndex] = start + item.length
                waiting.remove(at: position)
                if deferred, cursors[dayIndex] >= ScheduleDayHalf.noon { (deferred, position) = (false, 0) }
            }
        }
        for index in results.indices where results[index].why == nil {
            if let first = results[index].skipped.keys.min() { results[index].why = results[index].skipped[first] }
        }
        return firstDayEndsBefore
    }

    /// Puts the waiting lessons with a child a turn is for into that turn,
    /// in list order, while they fit (each stepping around its children's
    /// groups and the class's blocks), from the day's cursor on. Returns the
    /// day with each placed lesson added as a stretch the guide is busy.
    private static func placeInWindows(
        _ list: [UpNextTimingItem], day: UpNextTimingDay, at place: (dayIndex: Int, cursor: Int),
        waiting: inout [Int], into results: inout [UpNextTimedItem]
    ) -> UpNextTimingDay {
        if day.otherClassOnlyInWindows {
            return placeOtherClass(list, day: day, at: place, waiting: &waiting, into: &results)
        }
        var day = day
        for window in day.lessonWindows {
            var cursor = max(window.start, place.cursor)
            var position = 0
            while position < waiting.count {
                let index = waiting[position]
                let item = list[index]
                guard !item.children.isDisjoint(with: window.children), offDay(item, day: day) == nil,
                      let (start, _) = fit(item, day: day, from: cursor), start + item.length <= window.end,
                      item.specialCaseHalf(day, start: start) == nil
                else {
                    position += 1
                    continue
                }
                results[index].dayIndex = place.dayIndex
                results[index].start = start
                results[index].end = start + item.length
                let lesson = UpNextBusy(start: start, end: start + item.length, title: "the adolescents' lesson")
                day.guideBusy.append(lesson)
                cursor = start + item.length
                waiting.remove(at: position)
            }
        }
        return day
    }

    /// When a lesson waits until `start` only for its own children: the
    /// minute it could have started but for them (after any class block in
    /// the way), and the stretch they're away for, as a note.
    private static func childrenAway(
        _ item: UpNextTimingItem, day: UpNextTimingDay, from: Int, start: Int
    ) -> (from: Int, why: UpNextTimedItem.Why)? {
        guard start > from else { return nil }
        var free = day
        free.childrenBusy = []
        guard let (freeStart, _) = fit(item, day: free, from: from), freeStart < start else { return nil }
        let length = max(item.length, 1)
        let away = day.childrenBusy
            .filter { !$0.children.isDisjoint(with: item.children) && $0.end > freeStart && $0.start < start + length }
            .min { ($0.start, $0.end, $0.title) < ($1.start, $1.end, $1.title) }
        guard let away else { return nil }
        return (freeStart, .movedUp(title: away.title, children: item.children.intersection(away.children)))
    }

    /// Moves later lessons up into the gap from `from` to `until`: each whose
    /// children are all free, that isn't pinned, and that ends by `until`.
    /// The first in list order that can start right away goes first; when
    /// none can (a child busy for the gap's first minutes), the one that can
    /// start soonest. Returns the minute the gap's lessons end.
    private static func fillGap(
        after position: Int, in waiting: inout [Int], list: [UpNextTimingItem], day: UpNextTimingDay,
        dayIndex: Int, from: Int, until: Int, why: UpNextTimedItem.Why, into results: inout [UpNextTimedItem]
    ) -> Int {
        var cursor = from
        // The lesson waiting for the gap starts at `until`: one moved up
        // mustn't give its children a second lesson in that half.
        let waitingChildren = list[waiting[position]].children
        while cursor < until {
            var best: (place: Int, start: Int)?
            for place in waiting.indices.dropFirst(position + 1) {
                let item = list[waiting[place]]
                guard !item.isPinned, offDay(item, day: day) == nil, onlyInWindows(item, day: day) == nil,
                      let (start, _) = fit(item, day: day, from: cursor), start + item.length <= until,
                      item.specialCaseHalf(day, start: start) == nil,
                      doubled(item, start: start, day: day, dayIndex: dayIndex, list: list, results: results).isEmpty,
                      item.children.isDisjoint(with: waitingChildren)
                          || ScheduleDayHalf(minute: start) != ScheduleDayHalf(minute: until)
                else { continue }
                if start < (best?.start ?? .max) { best = (place, start) }
                if start == cursor { break }
            }
            guard let best else { break }
            let index = waiting[best.place]
            results[index].dayIndex = dayIndex
            results[index].start = best.start
            results[index].end = best.start + list[index].length
            if results[index].skipped.isEmpty { results[index].why = why }
            cursor = max(results[index].end, best.start + 1)
            waiting.remove(at: best.place)
        }
        return min(cursor, until)
    }

    /// The lesson's children who already have a lesson placed on the day in
    /// the half `start` falls in (noon divides them, as the day check does).
    private static func doubled(
        _ item: UpNextTimingItem, start: Int, day: UpNextTimingDay, dayIndex: Int, list: [UpNextTimingItem],
        results: [UpNextTimedItem]
    ) -> Set<String> {
        // A pinned lesson is Danny's own call: it keeps its place, and he
        // was asked first (`UpNextHalfDayCheck`).
        guard !item.isPinned, !item.isWholeClass, day.onePerHalf else { return [] }
        let half = ScheduleDayHalf(minute: start)
        var who = Set<String>()
        // A whole-class lesson isn't a child's lesson in the half.
        for (index, placed) in results.enumerated()
        where placed.dayIndex == dayIndex && list[index].id != item.id && !list[index].isWholeClass
            && ScheduleDayHalf(minute: placed.start) == half {
            who.formUnion(list[index].children.intersection(item.children))
        }
        return who.subtracting(day.mayDoubleUp[half] ?? [])
    }

    /// Why the group can't be given on `day` at all, if it can't.
    private static func offDay(_ item: UpNextTimingItem, day: UpNextTimingDay) -> UpNextTimedItem.Why? {
        if day.guideIsOut { return .noRoom }
        if item.movedOff.contains(day.day) { return .moved }
        let absent = item.children.intersection(day.absent)
        if !absent.isEmpty { return .absent(absent) }
        return item.specialCaseOff(day).map { .specialCase($0) }
    }

    /// When the lesson would fit but for its children: the title of the first
    /// of their stretches in the way.
    private static func awayRestOfDay(_ item: UpNextTimingItem, day: UpNextTimingDay, from: Int) -> String? {
        var free = day
        free.childrenBusy = []
        guard fit(item, day: free, from: from) != nil else { return nil }
        let mine = day.childrenBusy.filter { !$0.children.isDisjoint(with: item.children) && $0.end > from }
        return mine.min { $0.start < $1.start }?.title ?? "away"
    }

    /// The first start at or after `from` where the lesson fits, and the
    /// title of the first thing it stepped past; nil when none starts
    /// before clean-up.
    private static func fit(
        _ item: UpNextTimingItem, day: UpNextTimingDay, from: Int
    ) -> (Int, String?)? {
        var start = max(from, day.start)
        var stepped: String?
        let length = max(item.length, 1)
        for _ in 0..<maxSteps {
            guard start < day.cleanUp else { return nil }
            let end = start + length
            guard let clash = firstClash(item, day: day, start: start, end: end) else {
                return (start, stepped)
            }
            if stepped == nil { stepped = clash.title }
            // Step past the clash: never backwards, always forward.
            start = max(clash.end, start + 1)
        }
        return nil
    }

    /// The busy stretch that ends first among those the lesson would overlap.
    private static func firstClash(
        _ item: UpNextTimingItem, day: UpNextTimingDay, start: Int, end: Int
    ) -> UpNextBusy? {
        let mine = day.childrenBusy.filter { !$0.children.isDisjoint(with: item.children) }
        return (day.classBlocks + day.guideBusy + mine)
            .filter { $0.overlaps(start: start, end: end) }
            .min { ($0.end, $0.start, $0.title) < ($1.end, $1.start, $1.title) }
    }
}

nonisolated extension UpNextTiming {

    /// Why the lesson can't start at `start`, in that half of the day: a
    /// special case keeps it to the other half, or some of its children
    /// already have a lesson in this one (`doubled`).
    private static func keptFromHalf(
        _ item: UpNextTimingItem, start: Int, day: UpNextTimingDay, dayIndex: Int, list: [UpNextTimingItem],
        results: [UpNextTimedItem]
    ) -> UpNextTimedItem.Why? {
        if let words = item.specialCaseHalf(day, start: start) { return .specialCase(words) }
        let twice = doubled(item, start: start, day: day, dayIndex: dayIndex, list: list, results: results)
        return twice.isEmpty ? nil : .twiceInHalf(twice, ScheduleDayHalf(minute: start))
    }
}

nonisolated extension UpNextTiming {

    /// With the Merged classes add-on on: why one of the other class's
    /// lessons isn't given in the open day (only in the teacher's time with
    /// them, placed first by `placeOtherClass`).
    static func onlyInWindows(_ item: UpNextTimingItem, day: UpNextTimingDay) -> UpNextTimedItem.Why? {
        guard day.otherClassOnlyInWindows, !item.children.isDisjoint(with: day.otherClassChildren) else { return nil }
        return .waitsForOtherClassTime(day.lessonWindows.first?.title ?? "Your time with them")
    }

    /// The other class's lessons into the teacher's times with them, in list
    /// order: each time is shared evenly by the lessons waiting for it
    /// (rounded down to 5 minutes, at least `minutesPerGroup`, at most the
    /// lesson's own length), each placed
    /// one after another while it fits before the time ends. Returns the day
    /// with every time added as a stretch the guide is busy: the time is
    /// theirs, whatever is left of it.
    static func placeOtherClass(
        _ list: [UpNextTimingItem], day: UpNextTimingDay, at place: (dayIndex: Int, cursor: Int),
        waiting: inout [Int], into results: inout [UpNextTimedItem]
    ) -> UpNextTimingDay {
        var day = day
        let dayStart = day.day
        let theirs = { (item: UpNextTimingItem) in
            !item.children.isDisjoint(with: day.otherClassChildren) && offDay(item, day: day) == nil
                && (item.plannedDay.map { $0 <= dayStart } ?? true)
        }
        for window in day.lessonWindows where window.end > place.cursor {
            // The time is shared by the lessons planned for this day (and any
            // still waiting from an earlier one), never a later day's.
            let count = waiting.filter { theirs(list[$0]) }.count
            guard count > 0 else { continue }
            let groups = min(count, MergedClassesSettings.capacity(minutes: window.end - window.start))
            let share = max(MergedClassesSettings.minutesPerGroup, (window.end - window.start) / groups / 5 * 5)
            // Each lesson takes its share of the time, never longer than its own
            // length; a child has one lesson in each of these times.
            var cursor = max(window.start, place.cursor)
            var placedChildren = Set<String>()
            var position = 0
            while position < waiting.count {
                let index = waiting[position]
                var item = list[index]
                if !item.isPinned { item.length = min(item.length, share) }
                guard theirs(item), item.children.isDisjoint(with: placedChildren),
                      let (start, _) = fit(item, day: day, from: cursor),
                      start + item.length <= window.end, item.specialCaseHalf(day, start: start) == nil
                else {
                    position += 1
                    continue
                }
                results[index].dayIndex = place.dayIndex
                results[index].start = start
                results[index].end = start + item.length
                day.guideBusy.append(UpNextBusy(start: start, end: start + item.length, title: window.title))
                placedChildren.formUnion(item.children)
                cursor = start + item.length
                waiting.remove(at: position)
            }
        }
        for window in day.lessonWindows {
            day.guideBusy.append(UpNextBusy(start: window.start, end: window.end, title: window.title))
        }
        return day
    }
}
