// RosterSignalText.swift
// The roster's wording for each signal, shared by the Mac table, the iPhone
// and iPad rows, and their VoiceOver labels. Plain words, and a warning is
// always said as well as shown.

import Foundation

enum RosterSignalText {

    // MARK: - Today

    /// How a Today value is tinted. The word is always there too.
    enum Tone: Equatable {
        case here, late, absent, neutral
    }

    /// "Here", "Late 9:20", "Absent", "Left early 1:15", or "—" before a mark.
    static func today(_ presence: StudentSignals.Presence) -> String {
        switch presence {
        case .unmarked: return "—"
        case .here: return "Here"
        case .late(let arrived): return arrived.map { "Late \(time($0))" } ?? "Late"
        case .absent: return "Absent"
        case .leftEarly(let left): return left.map { "Left early \(time($0))" } ?? "Left early"
        }
    }

    static func tone(_ presence: StudentSignals.Presence) -> Tone {
        switch presence {
        case .here: return .here
        case .late: return .late
        case .absent: return .absent
        case .leftEarly, .unmarked: return .neutral
        }
    }

    /// "Here today", "Late today, arrived 9:20", "Not marked yet today".
    static func todaySpoken(_ presence: StudentSignals.Presence) -> String {
        switch presence {
        case .unmarked: return "Not marked yet today"
        case .here: return "Here today"
        case .late(let arrived): return arrived.map { "Late today, arrived \(time($0))" } ?? "Late today"
        case .absent: return "Absent today"
        case .leftEarly(let left): return left.map { "Left early today at \(time($0))" } ?? "Left early today"
        }
    }

    /// "9:20", as the attendance grid shows a mark's time (`AttendanceClock`).
    static func time(_ date: Date) -> String {
        AttendanceClock.string(date)
    }

    // MARK: - Last lesson

    /// The lesson's name, or a plain stand-in.
    static func lastLessonTitle(_ lesson: StudentSignals.LastLesson?) -> String {
        guard let lesson else { return "No lessons this year" }
        return lesson.name ?? "A lesson"
    }

    /// "today", "1 day ago", "7 days ago" (school days). "Today" only when it
    /// was given today: a lesson given on a Saturday reads "1 day ago" on Monday.
    static func lessonAge(_ lesson: StudentSignals.LastLesson, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(lesson.date, inSameDayAs: now) { return "today" }
        let days = max(lesson.schoolDays, 1)
        return days == 1 ? "1 day ago" : "\(days) days ago"
    }

    /// "Language · 7 days ago"; nil with no lesson.
    static func lastLessonDetail(_ lesson: StudentSignals.LastLesson?, now: Date, calendar: Calendar) -> String? {
        guard let lesson else { return nil }
        return joined(lesson.area, lessonAge(lesson, now: now, calendar: calendar))
    }

    /// "Last lesson Clauses, Language, 7 school days ago, overdue".
    static func lastLessonSpoken(
        _ lesson: StudentSignals.LastLesson?, overdue: Bool, now: Date, calendar: Calendar
    ) -> String {
        var parts: [String]
        if let lesson {
            let age = lessonAge(lesson, now: now, calendar: calendar)
            parts = ["Last lesson \(lastLessonTitle(lesson))", lesson.area,
                     age == "today" ? "today" : age.replacingOccurrences(of: "day", with: "school day")]
        } else {
            parts = ["No lessons this year"]
        }
        if overdue { parts.append("overdue") }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    // MARK: - Up next

    /// "today", "tomorrow", "Thu" within the week, "Dec 12" further out, and
    /// "planned Nov 28" for a planned day already gone; nil with no day.
    static func when(_ day: Date?, now: Date, calendar: Calendar) -> String? {
        guard let day else { return nil }
        let days = RosterSignalRules.calendarDays(from: now, to: day, calendar: calendar)
        switch days {
        case ..<0: return "planned \(day.formatted(.dateTime.month(.abbreviated).day()))"
        case 0: return "today"
        case 1: return "tomorrow"
        case 2...6: return day.formatted(.dateTime.weekday(.abbreviated))
        default: return day.formatted(.dateTime.month(.abbreviated).day())
        }
    }

    /// The day an Up next answer is for: the line's day, else the plan's.
    static func nextDay(_ next: StudentUpNext.NextLesson) -> Date? {
        next.upNextDay ?? next.scheduledFor
    }

    /// "Math · Thu"; nil with no next lesson.
    static func upNextDetail(_ next: StudentUpNext.NextLesson?, now: Date, calendar: Calendar) -> String? {
        guard let next else { return nil }
        return joined(next.subject, when(nextDay(next), now: now, calendar: calendar) ?? "")
    }

    /// "Up next Bead chains, Math, Thursday", or "Nothing up next".
    static func upNextSpoken(_ next: StudentUpNext.NextLesson?, now: Date, calendar: Calendar) -> String {
        guard let next else { return "Nothing up next" }
        var parts = ["Up next \(next.lessonName)", next.subject]
        if let day = nextDay(next) {
            let days = RosterSignalRules.calendarDays(from: now, to: day, calendar: calendar)
            if (2...6).contains(days) {
                parts.append(day.formatted(.dateTime.weekday(.wide)))
            } else if let when = when(day, now: now, calendar: calendar) {
                parts.append(when)
            }
        }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    // MARK: - Observed

    /// "today", "yesterday", "6 days ago", "3 weeks ago", "Never".
    static func observed(_ date: Date?, now: Date, calendar: Calendar) -> String {
        guard let date else { return "Never" }
        let days = RosterSignalRules.calendarDays(from: date, to: now, calendar: calendar)
        switch days {
        case ..<1: return "today"
        case 1: return "yesterday"
        case 2..<14: return "\(days) days ago"
        default: return "\(days / 7) weeks ago"
        }
    }

    /// "Observed 6 days ago", "Never observed, overdue".
    static func observedSpoken(_ date: Date?, overdue: Bool, now: Date, calendar: Calendar) -> String {
        let text = date == nil ? "Never observed" : "Observed \(observed(date, now: now, calendar: calendar))"
        return overdue ? "\(text), overdue" : text
    }

    // MARK: - Work

    /// "2 open", or "—" with none.
    static func work(_ openCount: Int) -> String {
        openCount > 0 ? "\(openCount) open" : "—"
    }

    static func workSpoken(_ openCount: Int) -> String {
        switch openCount {
        case 0: return "No open work"
        case 1: return "1 piece of open work"
        default: return "\(openCount) pieces of open work"
        }
    }

    // MARK: - The compact row

    /// The compact row's one line, in pieces: today's word (none before a
    /// mark), the lesson ("Next: Bead chains Thu", or the last lesson when
    /// that is overdue or nothing is next), and the observation only when it
    /// is overdue.
    struct CompactParts: Equatable {
        let today: String?
        let lesson: String
        let lessonOverdue: Bool
        let observation: String?
        /// "Met 12 school days ago", "Never met this year", only when she is due.
        var meeting: String?
    }

    static func compactParts(_ signals: StudentSignals, now: Date, calendar: Calendar) -> CompactParts {
        let lesson: String
        if !signals.isLessonOverdue, let next = signals.nextLesson {
            lesson = ["Next: \(next.lessonName)", when(nextDay(next), now: now, calendar: calendar)]
                .compactMap { $0 }.joined(separator: " ")
        } else if let last = signals.lastLesson {
            let age = lessonAge(last, now: now, calendar: calendar)
            lesson = age == "today" ? "Lesson today" : "Last lesson \(age)"
        } else {
            lesson = "No lessons this year"
        }
        var observation: String?
        if signals.isObservationOverdue(now: now, calendar: calendar) {
            observation = signals.lastObserved == nil
                ? "Never observed"
                : "Observed \(observed(signals.lastObserved, now: now, calendar: calendar))"
        }
        return CompactParts(
            today: signals.presence == .unmarked ? nil : today(signals.presence),
            lesson: lesson,
            lessonOverdue: signals.isLessonOverdue,
            observation: observation,
            meeting: signals.meeting.flatMap { $0.isDue ? MeetingRhythmText.met($0) : nil }
        )
    }

    // MARK: - Header and footer

    /// "24 in class · 21 here today"; before anyone is marked on a school day,
    /// "24 in class · attendance not taken yet"; on a day off, "24 in class".
    static func subtitle(_ counts: RosterCounts) -> String {
        let inClass = "\(counts.inClass) in class"
        guard counts.isSchoolDay else { return inClass }
        return counts.attendanceTaken
            ? "\(inClass) · \(counts.hereToday) here today"
            : "\(inClass) · attendance not taken yet"
    }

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

    private static func joined(_ first: String, _ second: String) -> String {
        [first, second].filter { !$0.isEmpty }.joined(separator: " · ")
    }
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
