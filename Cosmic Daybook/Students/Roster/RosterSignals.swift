// RosterSignals.swift
// What the Students page's pills say about each child: where she is today,
// her last lesson, when she was last observed on her own, her meeting
// standing and her next booked meeting.
//
// Overdue is one rule everywhere (students essentials 2026-12-04, item 12):
// no lesson in `lessonOverdueSchoolDays` school days, or no observation in
// `observationOverdueDays` days, or a meeting past her rhythm (`MeetingRhythm`,
// plan "Meeting rhythm and work chart"). An overdue child's pill carries a
// small orange dot, and VoiceOver says "overdue".

import Foundation

/// One child's roster signals, assembled from `StudentsViewModel`'s caches.
struct StudentSignals: Equatable {
    enum Presence: Equatable {
        /// No mark yet today.
        case unmarked
        case here
        /// Marked tardy: still here, with the time she arrived when known.
        case late(arrived: Date?)
        case absent
        /// Gone home early, with the time she left when known.
        case leftEarly(at: Date?)

        /// In the room today: here or late (a left-early child has gone home).
        var isHere: Bool {
            switch self {
            case .here, .late: return true
            case .unmarked, .absent, .leftEarly: return false
            }
        }

        var isAway: Bool {
            switch self {
            case .absent, .leftEarly: return true
            case .unmarked, .here, .late: return false
            }
        }
    }

    /// A child's last given lesson, with its name and area read from the lesson.
    struct LastLesson: Equatable {
        /// Nil when the lesson itself is gone.
        let name: String?
        let area: String
        let date: Date
        /// School days since it was given.
        let schoolDays: Int
    }

    var presence: Presence = .unmarked
    /// Nil when she has had no lesson in the last year.
    var lastLesson: LastLesson?
    var lastObserved: Date?
    /// Her meeting standing (`MeetingRhythm`); nil when it isn't read.
    var meeting: MeetingRhythmStatus?
    /// The day of her next booked meeting within `RosterSignalRules.soonDays`, if any.
    var meetingDay: Date?

    /// Past her meeting rhythm, or not met this school year (meetings on).
    var isMeetingDue: Bool { meeting?.isDue ?? false }

    /// School days since the last lesson; nil when there is none in a year.
    var schoolDaysSinceLesson: Int? { lastLesson?.schoolDays }

    var isLessonOverdue: Bool {
        RosterSignalRules.isLessonOverdue(schoolDaysSinceLesson: schoolDaysSinceLesson)
    }

    func isObservationOverdue(now: Date = Date(), calendar: Calendar = AppCalendar.shared) -> Bool {
        RosterSignalRules.isObservationOverdue(lastObserved, now: now, calendar: calendar)
    }

    func isOverdue(now: Date = Date(), calendar: Calendar = AppCalendar.shared) -> Bool {
        isLessonOverdue || isObservationOverdue(now: now, calendar: calendar) || isMeetingDue
    }
}

/// The thresholds behind the roster's warnings.
enum RosterSignalRules {
    /// School days without a lesson before the roster marks it overdue.
    static let lessonOverdueSchoolDays = 5
    /// Calendar days without an observation of her own before it is overdue.
    static let observationOverdueDays = 21
    /// How far ahead a birthday shows on a child's name: the coming six days,
    /// so a weekday name ("Birthday Tue") never means a week from today.
    static let birthdaySoonDays = 6
    /// How far ahead a booked meeting shows on a child's pill: the same six days.
    static let soonDays = birthdaySoonDays

    /// True with no lesson in the last year, or `lessonOverdueSchoolDays` or more since the last.
    static func isLessonOverdue(schoolDaysSinceLesson days: Int?) -> Bool {
        guard let days else { return true }
        return days >= lessonOverdueSchoolDays
    }

    /// True when she has never been observed, or not in `observationOverdueDays` days.
    static func isObservationOverdue(_ date: Date?, now: Date, calendar: Calendar) -> Bool {
        guard let date else { return true }
        return calendarDays(from: date, to: now, calendar: calendar) >= observationOverdueDays
    }

    static func calendarDays(from date: Date, to now: Date, calendar: Calendar) -> Int {
        calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)
        ).day ?? 0
    }

    /// Days until the child's next birthday, when it falls within
    /// `birthdaySoonDays` (0 = today); nil otherwise or with no birthday on file.
    static func daysUntilSoonBirthday(_ birthday: Date?, calendar: Calendar, today: Date = Date()) -> Int? {
        guard let birthday else { return nil }
        let next = RosterBirthday.nextOccurrence(of: birthday, using: calendar, today: today)
        return soonDays(until: next, calendar: calendar, today: today)
    }

    /// The same for the child's Hebrew birthday, counted in local days through
    /// the app's Gregorian calendar (`AppCalendar.shared`).
    static func daysUntilSoonHebrewBirthday(
        _ birthday: Date?, bornAfterSunset: Bool, calendar: Calendar = AppCalendar.shared, today: Date = Date()
    ) -> Int? {
        guard let next = RosterBirthday.nextHebrewOccurrence(
            of: birthday, bornAfterSunset: bornAfterSunset, using: calendar, today: today
        ) else { return nil }
        return soonDays(until: next, calendar: calendar, today: today)
    }

    private static func soonDays(until next: Date, calendar: Calendar, today: Date) -> Int? {
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: today), to: calendar.startOfDay(for: next)
        ).day ?? .max
        return days <= birthdaySoonDays ? days : nil
    }
}
