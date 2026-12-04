import Foundation

/// "School is in session today" on a day the guide's calendar calls no
/// school (Assistant audit 2026-12-04, item 5): she says so once, after a
/// question, and this iPhone treats today as a school day. The grid shows
/// in the day-off screen's place, marks save, and ParentLocker sends, since
/// its reads of the day go through `SiriHost.isSchoolDay`.
///
/// **On this iPhone only, and for that day only.** The notebook has no
/// shared "this day is a school day after all" word to reuse: its own grid
/// marks a day off after a warning (`dayOffConfirmed`), which keeps nothing.
/// The class's calendar rows (NonSchoolDay, SchoolDayOverride) are the
/// guide's, and an assistant changing them would move every school-day
/// count in his notebook and lose his holiday's reason, so the phone keeps
/// its own note here instead. The guide's calendar, his reminders and his
/// backstop sends are unchanged; the marks she saves sync as usual.
enum AssistantSchoolInSession {

    private static let key = "AssistantSchoolInSession.days"
    /// How long a day's note is kept: only today's is ever read, so a week
    /// is plenty for a phone whose clock or time zone moves.
    static let keepDays = 7

    /// Whether she said school is in session on `day`, on this iPhone.
    static func isConfirmed(_ day: Date, defaults: UserDefaults = .standard) -> Bool {
        (defaults.stringArray(forKey: key) ?? []).contains(AppCalendar.dayID(day))
    }

    /// Notes `day` as a school day on this iPhone, dropping notes older than `keepDays`.
    static func confirm(_ day: Date, now: Date = Date(), defaults: UserDefaults = .standard) {
        let oldest = AppCalendar.addingDays(-keepDays, to: AppCalendar.startOfDay(now))
        var days = (defaults.stringArray(forKey: key) ?? []).filter { id in
            guard id.hasPrefix("day_"), let seconds = Double(id.dropFirst(4)) else { return false }
            return Date(timeIntervalSince1970: seconds) >= oldest
        }
        let id = AppCalendar.dayID(day)
        if !days.contains(id) { days.append(id) }
        defaults.set(days, forKey: key)
    }

    /// Takes the note away again (tests; leaving the class).
    static func forgetAll(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }

    /// Whether the day-off screen offers the button: today only (the words
    /// say today, and only today sends), and only a phone that may mark it
    /// (not View only, not a day the guide locked). Not for a day still to come.
    static func offers(isToday: Bool, mayWrite: Bool, isLocked: Bool) -> Bool {
        isToday && mayWrite && !isLocked
    }

    static let buttonTitle = "School Is in Session Today"
    static let question = "Is school in session today?"
    static let questionMessage = "Your guide's calendar says there's no school today. This shows the class on "
        + "this iPhone so you can take attendance and send it as usual. The guide's calendar "
        + "doesn't change."
    static let confirmTitle = "Take Attendance"
}
