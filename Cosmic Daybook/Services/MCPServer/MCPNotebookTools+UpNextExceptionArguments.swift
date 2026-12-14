//
//  MCPNotebookTools+UpNextExceptionArguments.swift
//  Cosmic Daybook
//
//  The special case `up_next_exceptions` add and suggest build from Claude's
//  arguments. Anything the kind or how long can't use is refused with a
//  sentence naming the right block, never dropped: a dropped argument would
//  widen the case (a subject left off "isn't available" makes her out for
//  everything). A lesson or work it waits for is checked against the record
//  (she is on the work, the goal isn't met yet) and named in the reply.
//

import CoreData
import Foundation

extension MCPNotebookTools {

    /// The names Claude uses for each kind.
    static let exceptionKinds: [(name: String, kind: UpNextException.Kind)] = [
        ("unavailable", .unavailable), ("keep_apart", .keepApart), ("keep_with", .keepWith),
        ("two_in_half", .twoInHalf), ("pause_subject", .pauseSubject), ("move_up", .moveUp),
        ("move_down", .moveDown), ("only_in", .onlyIn), ("not_on", .notOn), ("at_most_per_week", .atMostPerWeek)
    ]

    /// The names Claude uses for each end.
    static let exceptionEnds: [(name: String, ends: UpNextException.EndsWhen)] = [
        ("caught_up", .caughtUp), ("lesson_given", .lessonGiven), ("mastered", .mastered),
        ("practice_caught_up", .practiceCaughtUp), ("work_finished", .workFinished),
        ("back_in_school", .backInSchool)
    ]

    /// The special case `add` and `suggest` save: built, then checked
    /// against what Claude sent and against the record.
    static func newException(
        _ arguments: [String: JSONValue], today: Date, in modelContext: NSManagedObjectContext
    ) throws -> UpNextException {
        let kindName = arguments["kind"]?.stringValue?.trimmed().lowercased() ?? ""
        guard let kind = exceptionKinds.first(where: { $0.name == kindName })?.kind else {
            throw MCPToolError("Say which kind: " + exceptionKinds.map(\.name).joined(separator: ", ") + ".")
        }
        let names = stringArrayArgument(arguments, "students")
        if !kind.isPair, !kind.allowsSeveral, names.count > 1 {
            throw MCPToolError("Give one child for \(kindName).")
        }
        let students = try names.map { try resolveStudent(named: $0, in: modelContext) }
        var lessonID: String?
        if let reference = (arguments["lesson_id"] ?? arguments["lesson"])?.stringValue?.trimmed(), !reference.isEmpty {
            lessonID = try resolveLessonReference(reference, in: modelContext).id?.uuidString
        }
        let exception = try upNextException(
            from: arguments, kind: kind, children: students.compactMap { $0.id?.uuidString },
            today: today, lessonID: lessonID
        )
        try refuseUnused(arguments, in: exception, kindName: kindName, today: today)
        try checkGoal(of: exception, in: modelContext)
        return exception
    }

    /// An argument this kind or how long can't use, refused rather than
    /// dropped, and a date already past. `upNextException(from:)` itself
    /// stays lenient, as the builder saves (`UpNextException.normalized`).
    private static func refuseUnused(
        _ arguments: [String: JSONValue], in exception: UpNextException, kindName: String, today: Date
    ) throws {
        let kind = exception.kind
        func given(_ key: String) -> Bool {
            if let text = arguments[key]?.stringValue { return !text.trimmed().isEmpty }
            if let list = arguments[key]?.arrayValue { return !list.isEmpty }
            return arguments[key] != nil && arguments[key] != .null
        }
        if given("subject"), !kind.takesSubject {
            throw MCPToolError(
                kind == .unavailable
                    ? "unavailable takes no subject. Use not_on for no lessons in a subject on some days."
                    : "\(kindName) takes no subject."
            )
        }
        let weekdayGiven = given("weekday") || given("weekdays")
        // The saved case has these cleared already; Claude's arguments still say them.
        if !kind.takesDays, try weekdayGiven || partArgument(arguments) != .allDay {
            throw MCPToolError(
                kind == .pauseSubject
                    ? "pause_subject holds every day, so it takes no weekday or part of the day. For no lessons "
                        + "in a subject on some days or in part of the day, use not_on."
                    : "\(kindName) takes no weekday or part of the day."
            )
        }
        if given("per_week"), kind != .atMostPerWeek {
            throw MCPToolError("per_week is for at_most_per_week.")
        }
        try refuseUnusedSpan(arguments, in: exception, weekdayGiven: weekdayGiven, given: given, today: today)
        if given("lesson_id") || given("lesson"), exception.lessonID == nil {
            throw MCPToolError("lesson_id is for ends_when lesson_given or mastered.")
        }
        if given("work_id"), exception.workID == nil {
            throw MCPToolError("work_id is for ends_when work_finished.")
        }
    }

    /// The dates: each only with the how long that uses it, and none past.
    private static func refuseUnusedSpan(
        _ arguments: [String: JSONValue], in exception: UpNextException, weekdayGiven: Bool,
        given: (String) -> Bool, today: Date
    ) throws {
        switch exception.span {
        case .oneDay:
            if weekdayGiven {
                throw MCPToolError(
                    given("date")
                        ? "one_day uses its date, not a weekday. Leave out weekday, or use every_week for that "
                            + "weekday every week."
                        : "one_day needs a date (YYYY-MM-DD), not a weekday. For that weekday every week, use "
                            + "how_long every_week."
                )
            }
            if given("until") || given("from") {
                throw MCPToolError("until and from are for until_date. For one day, give only date.")
            }
        case .everyWeek, .untilDate:
            if given("date") {
                throw MCPToolError("date is for one_day. For until_date give until (and from if it starts later).")
            }
            if exception.span == .everyWeek, given("until") || given("from") {
                throw MCPToolError("until and from are for until_date: give how_long until_date, or leave them out.")
            }
        }
        let todayStamp = UpNextLedger.dayString(today)
        if let day = exception.day, day < todayStamp, given("date") {
            throw MCPToolError("That date has passed. Give today or a later day.")
        }
        if let until = exception.until, until < todayStamp {
            throw MCPToolError("That until date has passed. Give today or a later day.")
        }
    }

    /// The lesson or work it waits for: she is on the work, and the goal
    /// isn't met already (it would end the day it was added).
    private static func checkGoal(of exception: UpNextException, in modelContext: NSManagedObjectContext) throws {
        guard let child = exception.children.first else { return }
        let childName = UUID(uuidString: child).flatMap { modelContext.object(CDStudent.self, id: $0) }?.shortName
            ?? "She"
        if exception.endsWhen == .workFinished, let workID = exception.workID {
            let work = try resolveWork(workID, in: modelContext)
            guard let childID = UUID(uuidString: child), involves(childID, in: work) else {
                throw MCPToolError("\(childName) isn't on that work. Give the id of a work she is on.")
            }
            let parts = (work.participants?.allObjects as? [CDWorkParticipantEntity]) ?? []
            let hersDone = parts.contains {
                $0.studentID.caseInsensitiveCompare(child) == .orderedSame && $0.completedAt != nil
            }
            if work.isClosed || hersDone {
                throw MCPToolError("\(childName) has already finished that work, so it would end at once.")
            }
        }
        guard let lessonID = exception.lessonID,
              exception.endsWhen == .lessonGiven || exception.endsWhen == .mastered else { return }
        let index = PresentationRecordIndex(lessonIDs: [lessonID, lessonID.lowercased()], in: modelContext)
        let record = [lessonID, lessonID.lowercased()].compactMap { index.givenByLesson[$0] }
            .flatMap { $0 }
            .first { $0.key.caseInsensitiveCompare(child) == .orderedSame }?.value
        let lesson = lessonName(lessonID, in: modelContext)
        if exception.endsWhen == .mastered, record?.mastered == true {
            throw MCPToolError("\(childName) has already mastered \(lesson), so it would end at once.")
        }
        if exception.endsWhen == .lessonGiven, record != nil {
            throw MCPToolError(
                "\(childName) has already had \(lesson). Give a lesson she hasn't had, or another end."
            )
        }
    }

    /// " Waits for the lesson Golden Beads." / " Waits for the work Bead Chains.", or "".
    static func goalWords(_ exception: UpNextException, in modelContext: NSManagedObjectContext) -> String {
        if let lessonID = exception.lessonID {
            return " Waits for the lesson \(lessonName(lessonID, in: modelContext))."
        }
        if let workID = exception.workID {
            return " Waits for the work \(workTitle(forID: workID, in: modelContext) ?? "that is no longer there")."
        }
        return ""
    }

    private static func lessonName(_ lessonID: String, in modelContext: NSManagedObjectContext) -> String {
        let name = UUID(uuidString: lessonID).flatMap { modelContext.object(CDLesson.self, id: $0) }?.name
        return name.flatMap { $0.isEmpty ? nil : $0 } ?? "that is no longer in the library"
    }

    /// A weekday name (or its first three letters) as 2 Monday … 6 Friday.
    private static func schoolWeekday(_ text: String) throws -> Int {
        let word = text.trimmed().lowercased()
        let index = word.count < 3 ? nil : (2...6).first {
            UpNextException.weekdayName($0).lowercased().hasPrefix(String(word.prefix(3)))
        }
        guard let index else { throw MCPToolError("A weekday is a school day, Monday to Friday.") }
        return index
    }

    /// The exception `add` and `suggest` save, from its arguments and the
    /// children's ids: a date with no how_long is that one day, two in a
    /// half day is the morning unless it says the afternoon, a weekly
    /// absence or allowance needs its weekday (or every_school_day), and it
    /// is saved as the builder saves it (`UpNextException.normalized`).
    /// `lessonID` is the lesson `lesson_id` named, already resolved.
    static func upNextException(
        from arguments: [String: JSONValue], kind: UpNextException.Kind, children: [String], today: Date,
        lessonID: String? = nil
    ) throws -> UpNextException {
        var exception = UpNextException(kind: kind, children: children)
        exception.fromNote = true
        if let note = arguments["note"]?.stringValue?.trimmed(), !note.isEmpty { exception.note = note }
        let date = try dayArgument(arguments, "date")
        let until = try dayArgument(arguments, "until")
        exception.span = try spanArgument(arguments, date: date, until: until)
        exception.part = try partArgument(arguments)
        let (days, everySchoolDay) = try weekdayArguments(arguments)
        if kind == .onlyIn || kind == .notOn {
            exception.weekdays = days.isEmpty ? nil : Array(Set(days)).sorted()
        } else if days.count > 1 {
            throw MCPToolError("Several weekdays are for only_in and not_on. Give one weekday, or add one a day.")
        } else {
            exception.weekday = days.first
        }
        if let date { exception.day = UpNextLedger.dayString(date) }
        if let until { exception.until = UpNextLedger.dayString(until) }
        if let from = try dayArgument(arguments, "from") { exception.from = UpNextLedger.dayString(from) }
        if exception.span == .oneDay, exception.day == nil { exception.day = UpNextLedger.dayString(today) }
        exception.subject = try subjectArgument(arguments)
        exception.perWeek = try perWeekArgument(arguments)
        try applyEnd(arguments, to: &exception, lessonID: lessonID)
        if exception.span == .everyWeek, kind == .unavailable || kind == .twoInHalf,
           exception.weekday == nil, !everySchoolDay {
            throw MCPToolError(
                "Say which weekday it's on (Monday to Friday), or weekday every_school_day for every school day."
            )
        }
        exception = exception.normalized()
        guard exception.isComplete else { throw MCPToolError(missing(in: exception)) }
        return exception
    }

    /// `how_long`; left out, until_date with an until, one_day with a date, else every_week.
    private static func spanArgument(
        _ arguments: [String: JSONValue], date: Date?, until: Date?
    ) throws -> UpNextException.Span {
        guard let howLong = arguments["how_long"]?.stringValue?.trimmed().lowercased(), !howLong.isEmpty else {
            return until != nil ? .untilDate : date != nil ? .oneDay : .everyWeek
        }
        let spans: [String: UpNextException.Span] = [
            "one_day": .oneDay, "every_week": .everyWeek, "until_date": .untilDate
        ]
        guard let span = spans[howLong] else { throw MCPToolError("how_long is one_day, every_week or until_date.") }
        return span
    }

    /// `weekday` and `weekdays` as 2 Monday … 6 Friday, and whether weekday said every school day.
    private static func weekdayArguments(_ arguments: [String: JSONValue]) throws -> ([Int], Bool) {
        var everySchoolDay = false
        var days: [Int] = []
        if let weekday = arguments["weekday"]?.stringValue?.trimmed().lowercased(), !weekday.isEmpty {
            if ["every_school_day", "every school day", "every day"].contains(weekday) {
                everySchoolDay = true
            } else {
                days.append(try schoolWeekday(weekday))
            }
        }
        days += try stringArrayArgument(arguments, "weekdays").map(schoolWeekday)
        return (days, everySchoolDay)
    }

    private static func subjectArgument(_ arguments: [String: JSONValue]) throws -> UpNextSubject? {
        guard let subject = arguments["subject"]?.stringValue?.trimmed().lowercased(), !subject.isEmpty else {
            return nil
        }
        guard let known = UpNextSubject(rawValue: subject) else {
            throw MCPToolError("subject is " + UpNextSubject.allCases.map(\.rawValue).joined(separator: ", ") + ".")
        }
        return known
    }

    /// `per_week`, 1 to 10: a number outside is refused, never brought into range.
    private static func perWeekArgument(_ arguments: [String: JSONValue]) throws -> Int? {
        guard let perWeek = arguments["per_week"]?.intValue else { return nil }
        guard (1...10).contains(perWeek) else {
            throw MCPToolError("per_week is how many lessons a week, from 1 to 10.")
        }
        return perWeek
    }

    /// `part`, folded ("All day", "all-day" and "all_day" alike); all day when left out.
    private static func partArgument(_ arguments: [String: JSONValue]) throws -> UpNextException.Part {
        let word = (arguments["part"]?.stringValue ?? "").trimmed().lowercased()
            .replacingOccurrences(of: " ", with: "_").replacingOccurrences(of: "-", with: "_")
        guard !word.isEmpty else { return .allDay }
        let parts: [String: UpNextException.Part] = ["all_day": .allDay, "morning": .morning, "afternoon": .afternoon]
        guard let part = parts[word] else { throw MCPToolError("part is all_day, morning or afternoon.") }
        return part
    }

    /// `ends_when`, `lesson_id` and `work_id`, checked against the kind.
    private static func applyEnd(
        _ arguments: [String: JSONValue], to exception: inout UpNextException, lessonID: String?
    ) throws {
        guard let word = arguments["ends_when"]?.stringValue?.trimmed().lowercased(), !word.isEmpty else { return }
        guard let ends = exceptionEnds.first(where: { $0.name == word })?.ends else {
            throw MCPToolError("ends_when is " + exceptionEnds.map(\.name).joined(separator: ", ") + ".")
        }
        let choices = UpNextException.EndsWhen.choices(for: exception.kind)
        guard choices.contains(ends) else {
            let allowed = exceptionEnds.filter { choices.contains($0.ends) }.map(\.name)
            throw MCPToolError(
                allowed.isEmpty
                    ? "This kind has no end of its own. Use how_long and until to end it on a date."
                    : "That end doesn't fit this kind. It can end when: " + allowed.joined(separator: ", ") + "."
            )
        }
        exception.endsWhen = ends
        if ends == .lessonGiven || ends == .mastered {
            guard let lessonID else {
                throw MCPToolError("ends_when \(word) needs lesson_id: the lesson's id or its name.")
            }
            exception.lessonID = lessonID
        }
        if ends == .workFinished {
            guard let workID = arguments["work_id"]?.stringValue?.trimmed(), UUID(uuidString: workID) != nil else {
                throw MCPToolError("ends_when work_finished needs work_id: the work's id.")
            }
            exception.workID = workID.uppercased()
        }
    }

    /// What an incomplete exception is missing, in one plain sentence.
    private static func missing(in exception: UpNextException) -> String {
        let kind = exception.kind
        if kind.isPair { return "Give exactly two different children." }
        if kind.allowsSeveral, exception.children.isEmpty { return "Give one or more children." }
        if !kind.allowsSeveral, Set(exception.children).count != 1 { return "Give one child." }
        if kind.needsSubject, exception.subject == nil {
            return "Say which subject: " + UpNextSubject.allCases.map(\.rawValue).joined(separator: ", ") + "."
        }
        if kind == .onlyIn || kind == .notOn {
            return "Say which weekdays (weekdays) or which part of the day (part)."
        }
        if kind == .atMostPerWeek { return "Say how many lessons a week with per_week (1 to 10)." }
        if exception.span == .untilDate { return "Give the last day as until (YYYY-MM-DD), on or after from." }
        return "Give one child."
    }
}
