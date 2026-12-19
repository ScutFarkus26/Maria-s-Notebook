// UpNextCalendarColumns.swift
// What one day column of the Up next Calendar shows (plan "Up next as day
// columns", 2026-12-18): how full the day is, the class's blocks folded into
// one line each, and who is away with someone else. Plain, so tests can
// check it; the views are in UpNextRunningCalendar.swift.
//
// - Fullness: the lessons' minutes against the free minutes, from the day's
//   start to clean-up less the class's blocks. "Day is full" once the lessons
//   take all of it, "N min left" under half an hour, else "1 hr 15 free".
// - Blocks that touch (lunch, recess, quiet time) fold into one line; a gap
//   between two starts a new one.
// - Away: the children's groups with another teacher or an event (a
//   co-teacher's group, Book Club, leaving early). The guide's own time with
//   a group (the adolescents' turn, the merged classes' time) is never away:
//   its lessons stay in the day's stack.

import Foundation

/// The tag under a day's name.
nonisolated enum UpNextDayFullness: Hashable, Sendable {
    /// Done for the Day was done on it.
    case done
    /// The lessons take all the free time, or more.
    case full
    /// Under half an hour left: the minutes.
    case almostFull(minutesLeft: Int)
    /// Half an hour or more left: the minutes.
    case free(minutes: Int)

    /// The minutes left under which a day is nearly full.
    static let nearlyFullBelow = 30

    static func of(lessonMinutes: Int, freeMinutes: Int, isDone: Bool = false) -> UpNextDayFullness {
        if isDone { return .done }
        let left = freeMinutes - lessonMinutes
        if left <= 0 { return .full }
        if left < nearlyFullBelow { return .almostFull(minutesLeft: left) }
        return .free(minutes: left)
    }

    /// "Day is full", "15 min left", "1 hr 15 free", "Done for the Day".
    var words: String {
        switch self {
        case .done: "Done for the Day"
        case .full: "Day is full"
        case .almostFull(let minutes): "\(minutes) min left"
        case .free(let minutes): UpNextCalendarWords.duration(minutes) + " free"
        }
    }

    /// The fill bar's share, 0…1.
    static func fill(lessonMinutes: Int, freeMinutes: Int, isDone: Bool = false) -> Double {
        if isDone { return 1 }
        guard freeMinutes > 0 else { return lessonMinutes > 0 ? 1 : 0 }
        return min(max(Double(lessonMinutes) / Double(freeMinutes), 0), 1)
    }
}

nonisolated enum UpNextCalendarWords {

    /// "45 min", "1 hr", "1 hr 15", "2 hr 30".
    static func duration(_ minutes: Int) -> String {
        let minutes = max(minutes, 0)
        let hours = minutes / 60
        let rest = minutes % 60
        if hours == 0 { return "\(rest) min" }
        return rest == 0 ? "\(hours) hr" : "\(hours) hr \(rest)"
    }

    /// "1 lesson", "7 lessons".
    static func lessons(_ count: Int) -> String {
        "\(count) \(count == 1 ? "lesson" : "lessons")"
    }

    /// "Meetings: Sarah M, Sarah Z", "Meeting: Sarah M"; nil with nobody.
    static func meetings(_ names: [String]) -> String? {
        guard !names.isEmpty else { return nil }
        return (names.count == 1 ? "Meeting: " : "Meetings: ") + names.joined(separator: ", ")
    }

    /// "3 not given → moved to Monday".
    static func notGiven(_ count: Int, movedTo day: String) -> String {
        "\(count) not given → moved to \(day)"
    }
}

/// One line for the class's blocks that run on from one another.
nonisolated struct UpNextFoldedBlock: Hashable, Sendable {
    var start: Int
    var end: Int
    /// In time order, each once: "Lunch", "Recess", "Quiet time".
    var titles: [String]

    /// "Lunch · Recess · Quiet time".
    var title: String { titles.joined(separator: " · ") }
}

nonisolated enum UpNextCalendarColumns {

    /// The blocks in time order, those that touch or overlap folded into
    /// one; a gap of a minute or more starts the next.
    static func fold(_ blocks: [UpNextBusy]) -> [UpNextFoldedBlock] {
        var result: [UpNextFoldedBlock] = []
        for block in blocks.sorted(by: { ($0.start, $0.end) < ($1.start, $1.end) }) where block.end > block.start {
            let title = block.title.prefix(1).uppercased() + block.title.dropFirst()
            if var last = result.last, block.start <= last.end {
                last.end = max(last.end, block.end)
                if !last.titles.contains(title) { last.titles.append(title) }
                result[result.count - 1] = last
            } else {
                result.append(UpNextFoldedBlock(start: block.start, end: block.end, titles: [title]))
            }
        }
        return result
    }

    /// The day's blocks as the column draws them: the class's own and the
    /// guide's turns elsewhere, folded. Meetings are a line of their own.
    static func blocks(on day: UpNextTimingDay) -> [UpNextFoldedBlock] {
        fold(day.classBlocks + day.guideBusy.filter { $0.meetingID == nil })
    }

    /// Minutes free for lessons: the day's start to clean-up, less the
    /// class's blocks (each minute once, however many blocks cover it).
    static func freeMinutes(on day: UpNextTimingDay) -> Int {
        let span = max(day.cleanUp - day.start, 0)
        let clipped = day.classBlocks.compactMap { block -> UpNextBusy? in
            var block = block
            block.start = max(block.start, day.start)
            block.end = min(block.end, day.cleanUp)
            return block.end > block.start ? block : nil
        }
        let covered = fold(clipped).reduce(0) { $0 + $1.end - $1.start }
        return max(span - covered, 0)
    }

    /// The day's tag from its lessons' times.
    static func fullness(
        on day: UpNextTimingDay, lessons: [(start: Int, end: Int)], isDone: Bool
    ) -> (tag: UpNextDayFullness, fill: Double) {
        let used = lessons.reduce(0) { $0 + max($1.end - $1.start, 0) }
        let free = freeMinutes(on: day)
        return (
            UpNextDayFullness.of(lessonMinutes: used, freeMinutes: free, isDone: isDone),
            UpNextDayFullness.fill(lessonMinutes: used, freeMinutes: free, isDone: isDone)
        )
    }

    /// Who is away from the room that day, with another teacher or at an
    /// event, by start: the children's groups, less the guide's own time
    /// with a group (a stretch that overlaps one of his lesson windows and
    /// takes only that window's children, or the other class's). Drawn
    /// within the day's start to clean-up; "not available" isn't a group.
    static func away(on day: UpNextTimingDay) -> [UpNextCalendarGroup] {
        let busy = day.childrenBusy.filter { stretch in
            !day.lessonWindows.contains { window in
                let ours = window.children.union(day.otherClassChildren)
                return stretch.start < window.end && window.start < stretch.end
                    && !stretch.children.isEmpty && stretch.children.isSubset(of: ours)
            }
        }
        return UpNextCalendarGroups.layout(busy, within: day.start...max(day.start, day.cleanUp))
    }
}
