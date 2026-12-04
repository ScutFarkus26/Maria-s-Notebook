// StudentOverviewSummary.swift
// What the Overview tab of a child's page says (students essentials
// 2026-12-03, item 16), as plain values: her last lesson, her next one, the
// last lesson in each area, her latest observation and this month's
// attendance. `StudentOverviewLoader` reads them from the store; the rules
// that decide them are here, so they can be checked without a screen.

import CoreData
import Foundation

struct StudentOverviewSummary: Equatable {
    var lastLesson: LastLesson?
    var upNext: UpNextLesson?
    var areas: [AreaTile] = []
    var observation: Observation?
    var attendance: AttendanceMonth?
    /// Today's mark, nil when she isn't marked (or today isn't a school day).
    var todayStatus: AttendanceStatus?

    /// Her last lesson: what it was, in which area, when, who else had it and
    /// where she stands with it.
    struct LastLesson: Equatable {
        let lessonName: String
        let area: String
        let date: Date
        /// The other children on the presentation, as the roster shows them ("Ben R").
        let classmates: [String]
        /// "Given", "Practicing", "Ready to check" or "Mastered".
        let standing: String
    }

    /// Her next lesson (`StudentUpNext`) with the size of the group it is planned for.
    struct UpNextLesson: Equatable {
        let lessonID: UUID
        let lessonName: String
        let subject: String
        /// The day it is planned or picked for, nil for an Inbox plan.
        let day: Date?
        /// The time of day when the plan has one.
        let time: Date?
        /// The children on her plan for it, her included; nil with no plan.
        let groupSize: Int?
        /// It is today's Up next pick, so Not ready can take her off it.
        let isTodaysPick: Bool
    }

    /// One area of the "Last lesson in each area" strip.
    struct AreaTile: Equatable, Identifiable {
        let area: String
        /// The day she last had a lesson in it.
        let lastGiven: Date?
        /// School days since then (`StudentAreaStrip.overdueSchoolDays`).
        let schoolDaysSince: Int?
        /// The day of her next planned lesson in it.
        let next: Date?

        var id: String { area }

        /// Five or more school days since her last lesson in it.
        var isOverdue: Bool {
            guard let schoolDaysSince else { return false }
            return schoolDaysSince >= StudentAreaStrip.overdueSchoolDays
        }
    }

    /// Her latest observation and how many class notes came after it.
    struct Observation: Equatable {
        let body: String
        let date: Date
        /// Whole-class notes written after it: about her day too, but not about her.
        let classNotesSince: Int
    }

    /// This month's attendance, so far.
    struct AttendanceMonth: Equatable {
        /// Days she was in the room: present, late or left early.
        var attended = 0
        /// School days this month up to today (today once she is marked).
        var schoolDays = 0
        /// Days she came late.
        var late = 0
        /// "November".
        var monthName = ""

        /// "2 of 2 school days · 1 late in November".
        var line: String {
            var parts = ["\(attended) of \(schoolDays) school \(schoolDays == 1 ? "day" : "days")"]
            if late > 0 { parts.append("\(late) late") }
            return parts.joined(separator: " · ") + " in \(monthName)"
        }
    }
}

// MARK: - The area strip

/// "Last lesson in each area": the six areas a child of the class has
/// lessons in every week, each with her last lesson and her next one.
enum StudentAreaStrip {

    /// Five school days without a lesson in an area (a whole week) flags it.
    static let overdueSchoolDays = 5

    /// The areas, in the strip's order, with the library areas filed under
    /// each (matched trimmed, in any case).
    static let areas: [(title: String, libraryAreas: [String])] = [
        ("Math", ["Math", "Mathematics"]),
        ("Geometry", ["Geometry"]),
        ("Language", ["Language"]),
        ("Biology", ["Biology", "Botany", "Zoology"]),
        ("Geography", ["Geography"]),
        ("History", ["History"])
    ]

    /// The strip area a library area counts toward, or nil for one the
    /// strip leaves out (Art, Parsha, …).
    static func area(forLibraryArea libraryArea: String) -> String? {
        let key = libraryArea.trimmingCharacters(in: .whitespacesAndNewlines)
        return areas.first { entry in
            entry.libraryAreas.contains { $0.caseInsensitiveCompare(key) == .orderedSame }
        }?.title
    }

    /// One tile per area: the latest of `given` and the earliest of `planned`
    /// in it, with the school days since the last lesson from `schoolDaysSince`.
    static func tiles(
        given: [(libraryArea: String, date: Date)],
        planned: [(libraryArea: String, date: Date)],
        schoolDaysSince: (Date) -> Int
    ) -> [StudentOverviewSummary.AreaTile] {
        var last: [String: Date] = [:]
        for row in given {
            guard let area = area(forLibraryArea: row.libraryArea) else { continue }
            last[area] = max(last[area] ?? .distantPast, row.date)
        }
        var next: [String: Date] = [:]
        for row in planned {
            guard let area = area(forLibraryArea: row.libraryArea) else { continue }
            next[area] = min(next[area] ?? .distantFuture, row.date)
        }
        return areas.map { entry in
            let lastGiven = last[entry.title]
            return StudentOverviewSummary.AreaTile(
                area: entry.title,
                lastGiven: lastGiven,
                schoolDaysSince: lastGiven.map(schoolDaysSince),
                next: next[entry.title]
            )
        }
    }
}

// MARK: - Her latest observation

enum StudentLatestObservation {

    /// Her latest observation among `notes`: a note about her alone or a group
    /// note naming her (`NoteAudience.herOwn`), dated when it was written, as
    /// the roster's "last observed" reads it. A whole-class note (a lesson
    /// note for everyone) isn't about her, and a note the app wrote itself
    /// isn't an observation. The class notes written after it are counted.
    static func latest(among notes: [CDNote], about studentID: UUID) -> StudentOverviewSummary.Observation? {
        let hers = notes.filter { note in
            !note.isDeleted && !note.isAppWritten && note.createdAt != nil && note.isAbout(studentID, .herOwn)
        }
        guard let latest = hers.max(by: { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }),
              let date = latest.createdAt else { return nil }
        let classSince = notes.filter { note in
            guard !note.isDeleted, !note.isAppWritten, let created = note.createdAt, created > date else {
                return false
            }
            return note.scopeIsAll && !note.isContextNote
        }
        return StudentOverviewSummary.Observation(
            body: latest.body.trimmingCharacters(in: .whitespacesAndNewlines),
            date: date,
            classNotesSince: classSince.count
        )
    }
}

// MARK: - Attendance this month

enum StudentAttendanceMonth {

    /// This month so far from her records (one per day, see
    /// `deduplicatedPerStudentDay()`): the days she was in the room, the
    /// days she came late (by `cameLate`, so late then left early is late
    /// too), and the school days. Today counts as a school day only once
    /// she is marked, so a morning before the roll doesn't read as a day
    /// missed.
    static func summary(
        records: [CDAttendanceRecord],
        schoolDaysBeforeToday: Int,
        todayIsSchoolDay: Bool,
        today: Date,
        calendar: Calendar = AppCalendar.shared
    ) -> StudentOverviewSummary.AttendanceMonth {
        var month = StudentOverviewSummary.AttendanceMonth()
        let todayStart = calendar.startOfDay(for: today)
        var markedToday = false
        for record in records {
            guard let date = record.date else { continue }
            switch record.status {
            case .present, .tardy, .leftEarly: month.attended += 1
            case .absent, .unmarked: break
            }
            if record.cameLate { month.late += 1 }
            if record.status != .unmarked, calendar.isDate(date, inSameDayAs: todayStart) { markedToday = true }
        }
        month.schoolDays = schoolDaysBeforeToday + (todayIsSchoolDay && markedToday ? 1 : 0)
        month.monthName = today.formatted(.dateTime.month(.wide))
        return month
    }
}

// MARK: - Words

enum StudentOverviewWords {

    /// "today", "yesterday", "tomorrow", "4 days ago", "Thu" (later this
    /// week), else "Nov 3".
    static func day(_ date: Date, today: Date = Date(), calendar: Calendar = AppCalendar.shared) -> String {
        let from = calendar.startOfDay(for: today)
        let to = calendar.startOfDay(for: date)
        let days = calendar.dateComponents([.day], from: from, to: to).day ?? 0
        switch days {
        case 0: return "today"
        case -1: return "yesterday"
        case 1: return "tomorrow"
        case -6 ... -2: return "\(-days) days ago"
        case 2...6: return date.formatted(.dateTime.weekday(.abbreviated))
        default:
            let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: today)
            return sameYear
                ? date.formatted(.dateTime.month(.abbreviated).day())
                : date.formatted(.dateTime.month(.abbreviated).day().year())
        }
    }

    /// "Ben, Hana and Kai".
    static func list(_ names: [String]) -> String {
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        default: return names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "")
        }
    }

    /// Where a child stands with a lesson she was given.
    static func standing(_ state: LessonPresentationState?) -> String {
        switch state {
        case .practicing: "Practicing"
        case .readyForAssessment: "Ready to check"
        case .proficient: "Mastered"
        case .presented, nil: "Given"
        }
    }

    /// "on her own", "small group of 4", "group of 9".
    static func group(_ size: Int) -> String {
        switch size {
        case ...1: "one on one"
        case 2...6: "small group of \(size)"
        default: "group of \(size)"
        }
    }

    /// The header's word for today's mark.
    static func today(_ status: AttendanceStatus) -> String? {
        switch status {
        case .present: "Here today"
        case .tardy: "Came late today"
        case .leftEarly: "Left early today"
        case .absent: "Absent today"
        case .unmarked: nil
        }
    }
}
