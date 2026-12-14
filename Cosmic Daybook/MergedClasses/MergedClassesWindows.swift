// MergedClassesWindows.swift
// The teacher's times with the other class on one day: the one place Up
// next's loader, its timing and Today read them from (plan "Merged classes
// add-on"). The add-on's own times when it has any; otherwise, for a
// notebook set up before the add-on, the guide's turns in the adolescent
// room (`AwayTurn.holdsAdolescentLessons`). Never both, so nothing doubles.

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
    /// The windows on `day`, earliest first. `turns` are that day's guide
    /// turns (`AwayDay.turns`); they count only when `settings` has no time.
    static func windows(
        on day: Date, settings: MergedClassesSettings, turns: [AwayTurn], calendar: Calendar
    ) -> [MergedClassWindow] {
        if settings.hasTimes {
            return settings.times(onDay: day, calendar: calendar).map {
                MergedClassWindow(start: $0.start, end: $0.end, title: settings.blockTitle, fromTurn: false)
            }
        }
        return turns.filter(\.holdsAdolescentLessons)
            .map {
                MergedClassWindow(
                    start: $0.startMinute, end: $0.endMinute, title: settings.blockTitle, fromTurn: true
                )
            }
            .sorted { $0.start < $1.start }
    }

    /// How many small groups the windows hold together; 0 for none.
    static func capacity(_ windows: [MergedClassWindow]) -> Int {
        guard !windows.isEmpty else { return 0 }
        return MergedClassesSettings.capacity(minutes: windows.reduce(0) { $0 + $1.minutes })
    }
}
