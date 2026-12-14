// MeetingRhythm.swift
// How often the guide meets each child, and whether she is due (plan
// "Meeting rhythm and work chart", Part 1).
//
// The rhythm is counted in school days, the Meetings queue's own clock
// (`SchoolCalendarService.schoolDaysSinceCreation`, which restarts at the
// school-year start). It lives on her record (`CDStudent.meetingRhythmDays`,
// schema 28): nil is the default, 0 is Off, 1 is every day. The default is the
// class's (Settings › Up next › Meetings, `MeetingSettings.classDays`, every
// 2 weeks until changed), and every week (5) while she is new when the class
// default is longer than that: within 6 weeks of the later of her start date
// and her last level change. Due is
// worked out from her last held meeting (a finished `StudentMeeting`); it is
// never stored. The roster, Today, the Meetings queue and Claude's
// `student_record` all read this one rule.

import CoreData
import Foundation

/// The guide's choice for one child.
nonisolated enum MeetingRhythmChoice: Hashable, CaseIterable, Identifiable, Sendable {
    /// The class default (every 2 weeks unless Settings says otherwise,
    /// every week while she's new).
    case standard
    /// Every school day.
    case everyDay
    /// Every 1–4 weeks.
    case weeks(Int)
    case off

    static let allCases: [MeetingRhythmChoice] = [
        .standard, .everyDay, .weeks(1), .weeks(2), .weeks(3), .weeks(4), .off
    ]

    var id: String {
        switch self {
        case .standard: "default"
        case .everyDay: "everyDay"
        case .weeks(let count): "weeks\(count)"
        case .off: "off"
        }
    }

    /// The stored value: nil for the default, 0 for Off, else school days.
    var storedDays: Int? {
        switch self {
        case .standard: nil
        case .everyDay: 1
        case .weeks(let count): count * MeetingRhythm.schoolDaysPerWeek
        case .off: 0
        }
    }

    init(storedDays: Int?) {
        guard let days = storedDays else {
            self = .standard
            return
        }
        if days <= 0 {
            self = .off
        } else if days == 1 {
            self = .everyDay
        } else {
            // A value set elsewhere that isn't whole weeks rounds to the nearest week.
            let weeks = Int((Double(days) / Double(MeetingRhythm.schoolDaysPerWeek)).rounded())
            self = .weeks(min(max(weeks, 1), 4))
        }
    }

    /// "Every week", "Every 3 weeks", "Off"; the default names itself.
    var title: String {
        switch self {
        case .standard: "Default"
        case .everyDay: "Every day"
        case .weeks(let count): MeetingRhythm.words(schoolDays: count * MeetingRhythm.schoolDaysPerWeek)
        case .off: "Off"
        }
    }
}

/// One child's meeting standing on a day.
nonisolated struct MeetingRhythmStatus: Equatable, Sendable {
    /// Her newest finished meeting.
    var lastHeld: Date?
    /// School days since `lastHeld`, counted from the school-year start
    /// when it was held before it. Nil when she has never met.
    var schoolDaysSince: Int?
    /// Her rhythm in school days; nil when meetings are off for her.
    var rhythmDays: Int?
    /// Whether her rhythm is the default.
    var isDefault: Bool
    /// Not met this school year, or `rhythmDays` or more school days since.
    var isDue: Bool

    /// Never met this school year (the year-start reset counts as not met).
    var isNeverMetThisYear: Bool { isDue && (lastHeld == nil || schoolDaysSince == nil) }

    /// How far past her rhythm she is, for ordering: never met first.
    var overdueBy: Int {
        guard isDue else { return Int.min }
        guard let schoolDaysSince, let rhythmDays else { return Int.max }
        return schoolDaysSince - rhythmDays
    }
}

nonisolated enum MeetingRhythm {
    static let schoolDaysPerWeek = 5
    /// Every 2 weeks: the class default until Settings changes it.
    static let standardClassDays = 10
    /// Every week, for a new child.
    static let newChildSchoolDays = 5
    /// A child is new for this many calendar days after she starts or changes level.
    static let newChildCalendarDays = 42

    // MARK: - Her rhythm

    static func choice(for student: CDStudent) -> MeetingRhythmChoice {
        MeetingRhythmChoice(storedDays: student.meetingRhythmDays?.intValue)
    }

    /// New: within `newChildCalendarDays` of the later of her start date and
    /// her last level change. A child with neither date is not new.
    static func isNew(
        started: Date?, levelChanged: Date?, now: Date = Date(), calendar: Calendar = AppCalendar.shared
    ) -> Bool {
        guard let since = [started, levelChanged].compactMap(\.self).max() else { return false }
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: since), to: calendar.startOfDay(for: now)
        ).day ?? .max
        return days >= 0 && days < newChildCalendarDays
    }

    static func isNew(_ student: CDStudent, now: Date = Date(), calendar: Calendar = AppCalendar.shared) -> Bool {
        isNew(started: student.dateStarted, levelChanged: student.dateLastPromoted, now: now, calendar: calendar)
    }

    /// Her default in school days: the class's, or every week while she's
    /// new when the class's is longer than a week.
    static func defaultDays(isNew: Bool, classDays: Int = MeetingSettings.classDays) -> Int {
        isNew && classDays > newChildSchoolDays ? newChildSchoolDays : classDays
    }

    /// Her rhythm in school days, nil when it is Off.
    static func days(
        for choice: MeetingRhythmChoice, isNew: Bool, classDays: Int = MeetingSettings.classDays
    ) -> Int? {
        switch choice {
        case .standard: defaultDays(isNew: isNew, classDays: classDays)
        case .everyDay, .weeks, .off: choice.storedDays.flatMap { $0 > 0 ? $0 : nil }
        }
    }

    static func days(for student: CDStudent, now: Date = Date()) -> Int? {
        days(for: choice(for: student), isNew: isNew(student, now: now))
    }

    // MARK: - Words

    /// "every week", "every 2 weeks"; "every 7 school days" for a count
    /// that isn't whole weeks. Capitalized when `capitalized`.
    static func words(schoolDays days: Int, capitalized: Bool = true) -> String {
        let weeks = days / schoolDaysPerWeek
        let text: String
        if days == 1 {
            text = "every day"
        } else if days % schoolDaysPerWeek == 0, weeks >= 1 {
            text = weeks == 1 ? "every week" : "every \(weeks) weeks"
        } else {
            text = "every \(days) school days"
        }
        return capitalized ? text.prefix(1).uppercased() + text.dropFirst() : text
    }

    /// The picker's label for the default: "Default (every 2 weeks)", or
    /// "Default (every week while she's new)".
    static func defaultTitle(isNew: Bool, classDays: Int = MeetingSettings.classDays) -> String {
        let days = defaultDays(isNew: isNew, classDays: classDays)
        let words = words(schoolDays: days, capitalized: false)
        return days != classDays ? "Default (\(words) while she's new)" : "Default (\(words))"
    }

    /// Her rhythm in words: "Every 2 weeks", "Every week (new)", "Off".
    static func summary(
        choice: MeetingRhythmChoice, isNew: Bool, classDays: Int = MeetingSettings.classDays
    ) -> String {
        guard let days = days(for: choice, isNew: isNew, classDays: classDays) else { return "Off" }
        let text = words(schoolDays: days)
        return choice == .standard && days != classDays ? text + " while she's new" : text
    }

    /// Overdue: due, and a school day past the day she fell due (she missed
    /// it), or never met this school year. Up next holds an overdue child's
    /// meeting time and plans lessons around it (Danny, 2026-12-13).
    static func isOverdue(_ status: MeetingRhythmStatus) -> Bool {
        guard status.isDue else { return false }
        guard let since = status.schoolDaysSince, let rhythm = status.rhythmDays else { return true }
        return since > rhythm
    }

    // MARK: - Due

    /// Due when meetings aren't off for her and she hasn't met this school
    /// year, or `rhythmDays` or more school days have passed since. A meeting
    /// held before the school year's first day (`epoch`) doesn't count.
    static func isDue(lastHeld: Date?, schoolDaysSince: Int?, rhythmDays: Int?, epoch: Date?) -> Bool {
        guard let rhythmDays else { return false }
        guard let lastHeld, let schoolDaysSince else { return true }
        if let epoch, lastHeld < epoch { return true }
        return schoolDaysSince >= rhythmDays
    }

    static func status(
        lastHeld: Date?, schoolDaysSince: Int?, choice: MeetingRhythmChoice, isNew: Bool,
        epoch: Date? = SchoolYearCounters.epoch, classDays: Int = MeetingSettings.classDays
    ) -> MeetingRhythmStatus {
        let rhythm = days(for: choice, isNew: isNew, classDays: classDays)
        let thisYear = lastHeld.map { held in epoch.map { held >= $0 } ?? true } ?? false
        return MeetingRhythmStatus(
            lastHeld: lastHeld,
            schoolDaysSince: thisYear ? schoolDaysSince : nil,
            rhythmDays: rhythm,
            isDefault: choice == .standard,
            isDue: isDue(lastHeld: lastHeld, schoolDaysSince: schoolDaysSince, rhythmDays: rhythm, epoch: epoch)
        )
    }

    // MARK: - Reading the store

    /// Each child's newest finished meeting. A meeting saved as not finished
    /// isn't a meeting held (domain logic review R13).
    static func lastHeldMeetings(
        for studentIDs: Set<UUID>? = nil, in context: NSManagedObjectContext
    ) -> [UUID: Date] {
        let request = CDFetchRequest(CDStudentMeeting.self)
        var predicates = [NSPredicate(format: "completed == YES AND date != nil")]
        if let studentIDs {
            predicates.append(NSPredicate(format: "studentID IN %@", studentIDs.map(\.uuidString)))
        }
        request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: predicates)
        var result: [UUID: Date] = [:]
        for meeting in context.safeFetch(request) {
            guard let id = UUID(uuidString: meeting.studentID), let date = meeting.date else { continue }
            if (result[id] ?? .distantPast) < date { result[id] = date }
        }
        return result
    }

    /// Every given child's standing on `now`, from her record and her last
    /// held meeting. School days are counted once per meeting.
    @MainActor
    static func statuses(
        for students: [CDStudent], now: Date = Date(), in context: NSManagedObjectContext
    ) -> [UUID: MeetingRhythmStatus] {
        let ids = Set(students.compactMap(\.id))
        guard !ids.isEmpty else { return [:] }
        let held = lastHeldMeetings(for: ids, in: context)
        var result: [UUID: MeetingRhythmStatus] = [:]
        for student in students {
            guard let id = student.id else { continue }
            let lastHeld = held[id]
            let since = lastHeld.map {
                SchoolCalendarService.shared.schoolDaysSinceCreation(createdAt: $0, asOf: now, using: context)
            }
            result[id] = status(
                lastHeld: lastHeld, schoolDaysSince: since, choice: choice(for: student),
                isNew: isNew(student, now: now)
            )
        }
        return result
    }

    /// Up to `limit` due children, most overdue first (never met first),
    /// leaving out the ones in `excluding` (absent today). Ties keep the
    /// order of `ids`.
    static func mostOverdue(
        _ ids: [UUID], statuses: [UUID: MeetingRhythmStatus], excluding: Set<UUID> = [], limit: Int = 3
    ) -> [UUID] {
        let index = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return ids
            .filter { statuses[$0]?.isDue == true && !excluding.contains($0) }
            .sorted { lhs, rhs in
                let left = statuses[lhs]?.overdueBy ?? 0
                let right = statuses[rhs]?.overdueBy ?? 0
                return left != right ? left > right : (index[lhs] ?? 0) < (index[rhs] ?? 0)
            }
            .prefix(limit)
            .map(\.self)
    }

    // MARK: - Writing

    /// Sets her rhythm on her record, stamping `modifiedAt`. Saves nothing.
    /// False when it was already so.
    @discardableResult
    static func set(_ choice: MeetingRhythmChoice, on student: CDStudent, now: Date = Date()) -> Bool {
        let stored = choice.storedDays
        guard student.meetingRhythmDays?.intValue != stored else { return false }
        student.meetingRhythmDays = stored.map { NSNumber(value: $0) }
        student.modifiedAt = now
        return true
    }
}
