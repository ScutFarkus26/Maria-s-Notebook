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
//  - A day runs from its start (8:45) to clean-up (3:15): no lesson starts
//    after clean-up. Today starts no earlier than now.
//  - Given lessons sit where they happened. A started lesson holds every
//    lesson after it until Given: at least its length, longer while it runs on.
//  - The guide gives one lesson at a time, in list order. A lesson steps past
//    the class's blocks (lunch, recess, quiet time, specials), the guide's own
//    turns, and any stretch one of its children is away (a Kodesh group,
//    leaving early): the whole group moves.
//  - A group with a child absent that day, or moved off the day at Start,
//    goes to the next school day; the others carry on.
//  - The first lesson that doesn't fit before clean-up ends the day. It and
//    everything after it go to the next school day, first.
//  - A later lesson never jumps into a gap a blocked one left: the list order
//    is the order the lessons are given.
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

    func overlaps(start lessonStart: Int, end lessonEnd: Int) -> Bool {
        end > start && lessonStart < end && lessonEnd > start
    }
}

/// One school day the list may run into.
nonisolated struct UpNextTimingDay: Sendable, Hashable {
    let day: Date
    /// Minutes after midnight the first lesson may start.
    var start: Int
    /// Clean-up: no lesson starts after this minute.
    var cleanUp: Int
    /// The whole class is busy (lunch, recess, quiet time, specials).
    var classBlocks: [UpNextBusy] = []
    /// The guide is busy (his turns in another room).
    var guideBusy: [UpNextBusy] = []
    /// The guide is out all day: no lessons.
    var guideIsOut = false
    /// Children away for a stretch: a co-teacher's group, leaving early.
    var childrenBusy: [UpNextBusy] = []
    /// Children absent all day (upper-cased IDs).
    var absent: Set<String> = []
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
        /// first day: where "Today probably ends here" is drawn. Nil when
        /// everything fits.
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
        var cursors = days.map(\.start)
        // Lessons given or started today hold the rest until they end; with
        // nothing started, the day runs from now.
        let held = placeFixed(list, firstDay: days[0], nowMinute: nowMinute, into: &results)
        cursors[0] = max(cursors[0], nowMinute ?? cursors[0], held)
        let ends = placeOpen(list, days: days, cursors: &cursors, into: &results)
        return Result(items: results, firstDayEndsBefore: ends)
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

    /// Places the open lessons in list order. Once one doesn't fit on a day,
    /// that day takes no more: everything after it goes to the next. Returns
    /// the index of the first lesson that didn't fit on the first day.
    private static func placeOpen(
        _ list: [UpNextTimingItem], days: [UpNextTimingDay], cursors: inout [Int],
        into results: inout [UpNextTimedItem]
    ) -> Int? {
        var closed = Array(repeating: false, count: days.count)
        var firstDayEndsBefore: Int?
        for (index, item) in list.enumerated() {
            guard case .open = item.state else { continue }
            for dayIndex in days.indices where !closed[dayIndex] {
                let day = days[dayIndex]
                if let reason = offDay(item, day: day) {
                    results[index].skipped[dayIndex] = reason
                    continue
                }
                if let (start, stepped) = fit(item, day: day, from: cursors[dayIndex]) {
                    results[index].dayIndex = dayIndex
                    results[index].start = start
                    results[index].end = start + item.length
                    if let stepped, results[index].skipped.isEmpty { results[index].why = .steppedPast(stepped) }
                    cursors[dayIndex] = start + item.length
                    break
                }
                // Only a lack of the class's time ends the day; a group kept
                // out by its own children moves on alone.
                if let away = awayRestOfDay(item, day: day, from: cursors[dayIndex]) {
                    results[index].skipped[dayIndex] = .awayRestOfDay(away)
                    continue
                }
                closed[dayIndex] = true
                results[index].skipped[dayIndex] = .noRoom
                if dayIndex == 0, firstDayEndsBefore == nil { firstDayEndsBefore = index }
            }
            if results[index].why == nil, let first = results[index].skipped.keys.min() {
                results[index].why = results[index].skipped[first]
            }
        }
        return firstDayEndsBefore
    }

    /// Why the group can't be given on `day` at all, if it can't.
    private static func offDay(_ item: UpNextTimingItem, day: UpNextTimingDay) -> UpNextTimedItem.Why? {
        if day.guideIsOut { return .noRoom }
        if item.movedOff.contains(day.day) { return .moved }
        let absent = item.children.intersection(day.absent)
        return absent.isEmpty ? nil : .absent(absent)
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
    /// title of the first thing it stepped past; nil when none starts by
    /// clean-up.
    private static func fit(
        _ item: UpNextTimingItem, day: UpNextTimingDay, from: Int
    ) -> (Int, String?)? {
        var start = max(from, day.start)
        var stepped: String?
        let length = max(item.length, 1)
        for _ in 0..<maxSteps {
            guard start <= day.cleanUp else { return nil }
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
