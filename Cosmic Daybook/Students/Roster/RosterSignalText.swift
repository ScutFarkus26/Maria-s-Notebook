// RosterSignalText.swift
// The Students page's wording: a pill's tag, the overdue key, the link to
// former students and the birthday tags. Plain words, and a warning is
// always said as well as shown.

import Foundation

enum RosterSignalText {

    // MARK: - The pill's tag

    /// At most one tag, first of: "Out today" (absent, or gone home early),
    /// "Meeting Thu" for a meeting booked in the coming six days, "Birthday
    /// Tue" (the first of `birthdays`, from `soonBirthdays`).
    static func pillTag(
        _ signals: StudentSignals, birthdays: [String], now: Date, calendar: Calendar
    ) -> RosterPillTag? {
        if signals.presence.isAway { return RosterPillTag(text: "Out today", kind: .out) }
        if let day = signals.meetingDay {
            let days = RosterSignalRules.calendarDays(from: now, to: day, calendar: calendar)
            if (0...RosterSignalRules.soonDays).contains(days) {
                let when = days == 0 ? "today" : day.formatted(.dateTime.weekday(.abbreviated))
                return RosterPillTag(text: "Meeting \(when)", kind: .meeting)
            }
        }
        if let birthday = birthdays.first { return RosterPillTag(text: birthday, kind: .birthday) }
        return nil
    }

    /// A former student's pill: how she left.
    static func formerTag(isTransferred: Bool) -> RosterPillTag {
        RosterPillTag(text: isTransferred ? "Transferred" : "Withdrawn", kind: .left)
    }

    // MARK: - Header and footer

    static let overdueLegend =
        "means overdue: no lesson in \(RosterSignalRules.lessonOverdueSchoolDays)+ school days, "
        + "no observation in \(RosterSignalRules.observationOverdueDays / 7)+ weeks, "
        + "or a meeting past her rhythm."

    /// "Former students (16)".
    static func formerLink(_ count: Int) -> String {
        "Former students (\(count))"
    }

    /// "Birthday today", or "Birthday Tue" within the week.
    static func birthday(inDays days: Int, calendar: Calendar, today: Date = Date()) -> String {
        guard days > 0 else { return "Birthday today" }
        let date = calendar.date(byAdding: .day, value: days, to: today) ?? today
        return "Birthday \(date.formatted(.dateTime.weekday(.abbreviated)))"
    }

    /// The birthday tags beside a child's name in a birthday week: "Birthday
    /// Wed", "Hebrew birthday Tue", either or both. None for a former student.
    /// The Hebrew one only with the Jewish school add-on's Hebrew birthdays on.
    static func soonBirthdays(
        of student: CDStudent, calendar: Calendar, today: Date = Date(), includesHebrew: Bool = true
    ) -> [String] {
        guard !student.hasLeft() else { return [] }
        var tags: [String] = []
        if let days = RosterSignalRules.daysUntilSoonBirthday(student.birthday, calendar: calendar, today: today) {
            tags.append(birthday(inDays: days, calendar: calendar, today: today))
        }
        if includesHebrew, let days = RosterSignalRules.daysUntilSoonHebrewBirthday(
            student.birthday, bornAfterSunset: student.bornAfterSunset, calendar: calendar, today: today
        ) {
            let date = calendar.date(byAdding: .day, value: days, to: today) ?? today
            tags.append(days == 0
                ? "Hebrew birthday today"
                : "Hebrew birthday \(date.formatted(.dateTime.weekday(.abbreviated)))")
        }
        return tags
    }
}

/// The one tag a child's pill carries (students pills, 2026-12-12).
struct RosterPillTag: Equatable {
    enum Kind: Equatable { case out, meeting, birthday, left }
    let text: String
    let kind: Kind
}

/// The numbers above the roster: the class, who's here, and each level filter's count.
struct RosterCounts: Equatable {
    var inClass = 0
    var hereToday = 0
    var upper = 0
    var adolescent = 0
    var attendanceTaken = false
    var isSchoolDay = true

    /// Counts over the enrolled children. A Lower child counts in the class
    /// (and under All) but has no filter of her own.
    static func make(
        enrolled: [CDStudent],
        presence: (UUID) -> StudentSignals.Presence,
        attendanceTaken: Bool,
        isSchoolDay: Bool
    ) -> RosterCounts {
        var counts = RosterCounts(attendanceTaken: attendanceTaken, isSchoolDay: isSchoolDay)
        for student in enrolled {
            counts.inClass += 1
            switch student.level {
            case .upper: counts.upper += 1
            case .adolescent: counts.adolescent += 1
            case .lower: break
            }
            if let id = student.id, presence(id).isHere { counts.hereToday += 1 }
        }
        return counts
    }

    func count(for filter: StudentsFilter) -> Int {
        switch filter {
        case .all: return inClass
        case .upper: return upper
        case .adolescent: return adolescent
        }
    }
}
