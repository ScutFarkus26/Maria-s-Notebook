// ScheduledMeeting+Time.swift
// A booked meeting's time (plan "Meetings at times"), kept without a schema
// change: the time of day in `date`. A booking at exactly the start of its
// day has no set time, and Today places it in a free gap; any other time of
// day is a set time, and the meeting is pinned there.
//
// Every reader of `date` matches the day by a day range, `startOfDay` or
// `isSameDay` (audited 2026-12-13, listed in the plan), so a build from
// before times still shows a timed booking on the right day, and moving it
// to another day there drops the time, which is right: a new day is placed
// afresh.

import Foundation

nonisolated extension CDScheduledMeeting {

    /// The set start, in minutes after midnight; nil when Today places it.
    var setMinute: Int? {
        guard let date else { return nil }
        return MeetingTime.setMinute(of: date)
    }

    /// The day it is booked for (start of day).
    var bookedDay: Date? {
        date.map { AppCalendar.startOfDay($0) }
    }

    /// Pins the meeting at `minute` on its day, or lets Today place it (nil).
    /// Doesn't save.
    func setTime(minute: Int?) {
        let day = bookedDay ?? AppCalendar.startOfDay(Date())
        date = MeetingTime.date(day: day, minute: minute)
    }
}

/// The plain rule, for code that holds a date rather than a booking.
nonisolated enum MeetingTime {

    /// The minute after midnight a booking's date sets, nil at the start of its day.
    static func setMinute(of date: Date, calendar: Calendar = AppCalendar.shared) -> Int? {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        return minute > 0 ? minute : nil
    }

    /// `day` at `minute`, or the start of `day` when `minute` is nil (or 0).
    static func date(day: Date, minute: Int?, calendar: Calendar = AppCalendar.shared) -> Date {
        let start = calendar.startOfDay(for: day)
        guard let minute, minute > 0 else { return start }
        return calendar.date(byAdding: .minute, value: min(minute, 24 * 60 - 1), to: start) ?? start
    }

    /// "9:40".
    static func words(_ minute: Int) -> String {
        UpNextRunningWords.time(minute)
    }

    /// The minute now, for a day that is today.
    static func nowMinute(on day: Date, now: Date = Date(), calendar: Calendar = AppCalendar.shared) -> Int? {
        guard calendar.isDate(day, inSameDayAs: now) else { return nil }
        return calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
    }
}
