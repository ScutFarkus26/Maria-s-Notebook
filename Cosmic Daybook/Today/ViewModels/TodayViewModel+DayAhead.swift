// TodayViewModel+DayAhead.swift
// Up next's plan on a later day (Danny, 2026-12-15: "why are no lessons
// planned for tomorrow?"). Up next adds a day's lessons to the calendar on
// the morning of that day, so a day ahead held only its meetings. Today now
// shows the lessons Up next means to give that day, read the way "Ready for
// <day>" reads them (`ReadyForTomorrow.load`), and writes nothing.
// It looks two weeks ahead (Danny: "two weeks that change as the day goes
// on"): read again on every reload, so a lesson given, an absence or a
// change moves the later days with it. The further out, the rougher.

import CoreData
import Foundation

extension TodayViewModel {

    /// Weekdays ahead Today's preview plans: two weeks.
    static let dayAheadWeekdays = 10

    /// Reads `dayAheadPreview` for `day`: empty unless `day` is a school day
    /// after today. Plans already on the calendar are left out: the agenda
    /// shows those.
    func refreshDayAheadPreview(day: Date, now: Date = Date()) {
        let calendar = AppCalendar.shared
        let today = calendar.startOfDay(for: now)
        let shown = calendar.startOfDay(for: day)
        guard shown > today, SchoolDayChecker.isSchoolDay(shown, using: context),
              let dayBefore = calendar.date(byAdding: .day, value: -1, to: shown) else {
            if !dayAheadPreview.isEmpty { dayAheadPreview = [] }
            return
        }
        let list = ReadyForTomorrow.readOnlyRunningList(context: context, previewWeekdays: Self.dayAheadWeekdays)
        let ready = ReadyForTomorrow.load(today: dayBefore, runningList: list, context: context, calendar: calendar)
        guard calendar.isDate(ready.day, inSameDayAs: shown) else {
            if !dayAheadPreview.isEmpty { dayAheadPreview = [] }
            return
        }
        dayAheadPreview = ready.lessons
            .filter { $0.planObjectID == nil }
            .sorted { ($0.start ?? .max) < ($1.start ?? .max) }
    }
}
