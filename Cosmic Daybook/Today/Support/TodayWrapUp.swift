// TodayWrapUp.swift
// Teaching or Wrap-up (plan "Today in two halves", step 6, Danny's option C).
//
// From 3 PM on a school day (`TodaySweepCount.endOfDayHour`, the hour the
// sweep already counts today's lessons from) Today turns into a wrap-up
// page: answer what wasn't recorded, today's lessons still open, tomorrow's
// lessons with Print pages, and a note and the todos before you leave. It
// switches by itself; flipping the switch by hand is remembered for that day,
// on this device only (`UserDefaults`, one key per date, like the day-card
// dismissal). Nothing is synced and nothing new is stored in the notebook.
//
// Any other day than today, and a day without school, is always Teaching.
// Nothing here reads the clock: `now` is handed in.

import Foundation

enum TodayWrapUp {

    enum Mode: String, CaseIterable, Sendable {
        case teaching
        case wrapUp

        var title: String {
            switch self {
            case .teaching: "Teaching"
            case .wrapUp: "Wrap-up"
            }
        }
    }

    /// What Today shows by itself at `now`.
    static func automatic(
        now: Date, isSchoolDay: Bool, showsToday: Bool, calendar: Calendar = AppCalendar.shared
    ) -> Mode {
        guard isSchoolDay, showsToday else { return .teaching }
        return calendar.component(.hour, from: now) >= TodaySweepCount.endOfDayHour ? .wrapUp : .teaching
    }

    /// What Today shows: the hand-picked choice for the day, else `automatic`.
    /// A choice counts only on the day it was made, and only while Today
    /// shows that day.
    static func mode(
        now: Date, isSchoolDay: Bool, showsToday: Bool, choice: Mode?, calendar: Calendar = AppCalendar.shared
    ) -> Mode {
        guard isSchoolDay, showsToday else { return .teaching }
        return choice ?? automatic(now: now, isSchoolDay: isSchoolDay, showsToday: showsToday, calendar: calendar)
    }

    /// Whether the switch shows at all: only on today, on a school day.
    static func showsSwitch(isSchoolDay: Bool, showsToday: Bool) -> Bool { isSchoolDay && showsToday }

    /// The moment Today should look again: 3 PM on `now`'s day while it is
    /// still before then, else nil (nothing changes until the day does).
    static func nextSwitch(after now: Date, calendar: Calendar = AppCalendar.shared) -> Date? {
        guard let switchTime = calendar.date(
            bySettingHour: TodaySweepCount.endOfDayHour, minute: 0, second: 0, of: now
        ), switchTime > now else { return nil }
        return switchTime
    }

    // MARK: - The day's choice

    /// "Today.wrapUpChoice.2026-12-10".
    static func choiceKey(for day: Date) -> String {
        UserDefaultsKeys.todayWrapUpChoicePrefix + DateFormatters.isoDateLocal.string(from: day)
    }

    /// The choice made by hand for `day`, if any.
    static func choice(for day: Date, in defaults: UserDefaults = .standard) -> Mode? {
        defaults.string(forKey: choiceKey(for: day)).flatMap(Mode.init(rawValue:))
    }

    /// Remembers `mode` for `day`. Picking what Today would show by itself
    /// forgets the choice, so the day goes back to switching on its own.
    static func setChoice(
        _ mode: Mode, for day: Date, automatic: Mode, in defaults: UserDefaults = .standard
    ) {
        if mode == automatic {
            defaults.removeObject(forKey: choiceKey(for: day))
        } else {
            defaults.set(mode.rawValue, forKey: choiceKey(for: day))
        }
    }
}
