// MergedClassesWindows.swift
// The teacher's times with the other class on one day: the one place Up
// next's loader, its timing and Today read them from (plan "Merged classes
// add-on"): the add-on's own times, less any the guide's turn in the
// adolescent room was cancelled over that day.

import Foundation

/// One stretch of the day the teacher spends with the other class.
nonisolated struct MergedClassWindow: Sendable, Hashable {
    /// Minutes after midnight.
    var start: Int
    var end: Int
    var title: String
    /// Read from a Schedules turn rather than the add-on's own times.
    var fromTurn: Bool

    var minutes: Int { max(0, end - start) }
    var half: UpNextHalf { start < ScheduleDayHalf.noon ? .morning : .afternoon }
    /// How many small groups it holds (`MergedClassesSettings.capacity`).
    var capacity: Int { MergedClassesSettings.capacity(minutes: minutes) }
    /// "10:15–11:00".
    var rangeText: String { MergedClassesSettings.clock(start) + "–" + MergedClassesSettings.clock(end) }

    func contains(minute: Int) -> Bool { minute >= start && minute < end }
}

nonisolated enum MergedClassesWindows {
    /// The windows on `day`, earliest first: the add-on's own times on that
    /// weekday (an unset add-on has already read the guide's turns into
    /// them, `MergedClassesLegacy`; saved settings with no time plan
    /// nothing). `turns` are that day's guide turns as Schedules resolves
    /// them (`AwayDay.turns`); `weeklyTurns` the guide's weekly blocks in the
    /// adolescent room. A time that one of those weekly blocks overlaps is
    /// skipped on a day Schedules has no turn of theirs over it (the block
    /// was cancelled for that day).
    static func windows(
        on day: Date, settings: MergedClassesSettings, turns: [AwayTurn],
        weeklyTurns: [MergedClassesLegacy.Turn] = [], calendar: Calendar
    ) -> [MergedClassWindow] {
        let weekday = MergedClassesSettings.weekday(of: day, calendar: calendar)
        let todays = turns.filter(\.holdsAdolescentLessons)
        return settings.times(onDay: day, calendar: calendar)
            .filter { time in
                let weekly = weeklyTurns.contains {
                    $0.weekday == weekday && $0.start < time.end && time.start < $0.start + $0.length
                }
                return !weekly || todays.contains { $0.startMinute < time.end && time.start < $0.endMinute }
            }
            .map { MergedClassWindow(start: $0.start, end: $0.end, title: settings.blockTitle, fromTurn: false) }
            .sorted { $0.start < $1.start }
    }

    /// How many small groups the windows hold together; 0 for none.
    static func capacity(_ windows: [MergedClassWindow]) -> Int {
        guard !windows.isEmpty else { return 0 }
        return MergedClassesSettings.capacity(minutes: windows.reduce(0) { $0 + $1.minutes })
    }
}
