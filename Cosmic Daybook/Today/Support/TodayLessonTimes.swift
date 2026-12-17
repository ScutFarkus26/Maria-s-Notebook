// TodayLessonTimes.swift
// When a lesson on Today happens, in the afternoon as well as the morning
// (Danny's Today at 1:21 PM on 2026-12-16): which lessons' time has passed,
// so the Next card skips them and they carry a "Time passed" line, and the
// words in an untimed lesson's time column, from Up next's running list
// ("~2:10", "No room today"). Pure: the view passes now and the day.

import Foundation

nonisolated enum TodayLessonTimes {

    /// One lesson as the passed rule reads it.
    struct Lesson: Sendable, Equatable {
        var half: DayPeriod
        /// The time Danny set, minutes after midnight.
        var setMinute: Int?
        /// Minutes.
        var length: Int
        /// The end of the teacher's time with the other class it sits in.
        var blockEnd: Int?
        var isStarted = false
        var isGiven = false
    }

    /// Whether the lesson's time on today has gone by, `now` being the minute
    /// now on the day shown (nil on another day): its block with the other
    /// class has ended, its set time has run its length, or, with neither,
    /// it is a morning lesson and the morning is over. A lesson started or
    /// given never has.
    static func isPassed(_ lesson: Lesson, now: Int?, morningEnds: Int) -> Bool {
        guard let now, !lesson.isGiven, !lesson.isStarted else { return false }
        if let end = lesson.blockEnd { return now >= end }
        if let start = lesson.setMinute { return now >= start + lesson.length }
        return lesson.half == .morning && now >= morningEnds
    }

    /// Where the morning ends: the start of the class block that runs over
    /// noon (lunch), else noon.
    static func morningEnds(classBlocks: [UpNextBusy]) -> Int {
        classBlocks.filter { $0.start <= ScheduleDayHalf.noon && $0.end > ScheduleDayHalf.noon }
            .map(\.start).min() ?? ScheduleDayHalf.noon
    }

    /// The next time with the other class after `day`: the first later
    /// school day in `days` with a turn in their room, and its start.
    static func nextOtherClassTime(after day: Date, in days: [UpNextTimingDay], calendar: Calendar)
        -> (day: Date, minute: Int)? {
        let start = calendar.startOfDay(for: day)
        for timing in days where calendar.startOfDay(for: timing.day) > start {
            if let first = timing.lessonWindows.map(\.start).min() { return (timing.day, first) }
        }
        return nil
    }

    /// What an untimed lesson's time column says.
    enum Column: Sendable, Equatable {
        /// "~2:10": where the running list expects it to start.
        case estimate(Int)
        /// It doesn't fit before clean-up.
        case noRoom
        /// Up next moved it to another day for a child (a second lesson in
        /// the half, a special case).
        case notToday
        /// "AM" or "PM": Up next's half, when there's nothing better.
        case half(DayPeriod)

        var text: String {
            switch self {
            case .estimate(let minute): "~" + UpNextRunningWords.time(minute)
            case .noRoom: "No room today"
            case .notToday: "Not today"
            case .half(let half): half == .morning ? "AM" : "PM"
            }
        }

        /// Drawn orange: it won't happen today as things stand.
        var warns: Bool { self == .noRoom || self == .notToday }
    }

    /// The column for a lesson with no set time, not given: no estimate for
    /// one whose time has passed (it carries the "Time passed" line), else
    /// no room, not today, or the running list's start, else the pick's half.
    static func column(
        estimate: Int?, noRoom: Bool, movedOff: Bool = false, isPassed: Bool, pickHalf: DayPeriod?
    ) -> Column? {
        if !isPassed {
            if noRoom { return .noRoom }
            if movedOff { return .notToday }
            if let estimate { return .estimate(estimate) }
        }
        return pickHalf.map(Column.half)
    }
}
