//
//  MCPNotebookTools+DataChecks.swift
//  Cosmic Daybook
//
//  Records that look wrong and that nothing repairs on its own.
//
//  Two kinds of bad data were written by old code (the 2026-10-10 bug hunt),
//  and the guide chose to look at them rather than have every device rewrite
//  them: a child's history row left on the old lesson when Change Lesson
//  moved a given presentation to another one, and a birthday before 1900,
//  which a spreadsheet import stored when it read "3/5/15" as the year 3.
//  A third (2026-11-20, domain-logic review A13): attendance marks whose
//  details don't fit the mark, which a restore or an import writes field by
//  field; `CDAttendanceRecord.normalize` puts each right at its next change.
//  This tool only lists them, with citations, so they can be checked and
//  fixed by hand. It writes nothing. A fourth (2026-11-27): what the last
//  weekly sweep of lesson files no lesson uses found and moved to the Trash
//  (`LessonFileOrphanSweep`), read from this Mac's record of it.
//

import CoreData
import Foundation

extension MCPNotebookTools {

    static func dataChecksTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "data_checks",
            title: "Data Checks",
            description: "Lists records that look wrong and that nothing repairs on its own, for the guide "
                + "to look at; changes nothing. history_lessons: a child's history row filed under a "
                + "different lesson than the given presentation it belongs to (left behind when Change "
                + "Lesson moved a presentation before 2026-10-10; opening the presentation in the app and "
                + "saving it moves its rows). early_birthdays: birthdays before 1900, which an old "
                + "spreadsheet import stored by reading a two-digit year as a year like 0015. "
                + "attendance_pairs: attendance marks whose details don't fit the mark (a reason on a "
                + "present mark, a return time on an absence), which a restore or an import can write; "
                + "the next change to the mark puts it right. lesson_files: what the last weekly sweep "
                + "found of lesson files no lesson uses, and how many it moved to the Trash. library: the "
                + "lesson library's loose ends, each listing the lessons concerned (name, area › sub-area): "
                + "the same name in two strands, names in an area that are nearly the same, lessons with a "
                + "placeholder name (untitled, new lesson, unnamed in the album), strands in an area named "
                + "almost alike, lessons whose order in their strand differs from their album page order "
                + "(read-only: nothing is reordered), and lessons planned in the next 7 school days that have "
                + "no pages. Without check, runs all five.",
            inputSchema: [
                "type": "object",
                "properties": [
                    "check": [
                        "type": "string",
                        "enum": [
                            .string(DataChecks.historyLessons), .string(DataChecks.earlyBirthdays),
                            .string(DataChecks.attendancePairs), .string(DataChecks.lessonFiles),
                            .string(DataChecks.library)
                        ],
                        "description": "Run only this check"
                    ]
                ]
            ],
            annotations: .readOnly,
            handler: { arguments in
                try describeDataChecks(arguments: arguments, in: context())
            }
        )
    }

    static func describeDataChecks(
        arguments: [String: JSONValue], in modelContext: NSManagedObjectContext, defaults: UserDefaults = .standard
    ) throws -> String {
        let check = nonEmpty(arguments["check"]?.stringValue)
        let known = [
            DataChecks.historyLessons, DataChecks.earlyBirthdays, DataChecks.attendancePairs, DataChecks.lessonFiles,
            DataChecks.library
        ]
        if let check, !known.contains(check) {
            throw MCPToolError(
                "Unknown check \"\(check)\". Use \(known.joined(separator: ", ")), or leave it out for all five."
            )
        }
        var sections = ["Data checks (read-only; nothing was changed)."]
        if check == nil || check == DataChecks.historyLessons {
            sections.append(describeMisfiledHistoryRows(in: modelContext))
        }
        if check == nil || check == DataChecks.earlyBirthdays {
            sections.append(describeEarlyBirthdays(in: modelContext))
        }
        if check == nil || check == DataChecks.attendancePairs {
            sections.append(describeMismatchedAttendance(in: modelContext))
        }
        if check == nil || check == DataChecks.lessonFiles {
            sections.append(describeLessonFileSweep(LessonFileOrphanSweep.lastReport(in: defaults)))
        }
        if check == nil || check == DataChecks.library {
            sections.append(describeLibrary(in: modelContext))
        }
        return sections.joined(separator: "\n\n")
    }

    private static let dataCheckLineLimit = 200

    private static func describeMisfiledHistoryRows(in modelContext: NSManagedObjectContext) -> String {
        let misfiled = DataChecks.misfiledHistoryRows(in: modelContext)
        guard !misfiled.isEmpty else {
            return "History rows on a different lesson than their presentation: none."
        }
        let lessonIDs = Set(misfiled.flatMap { [$0.row.lessonID, $0.presentation.lessonID] })
        let lessons = DataChecks.lessonNames(ids: lessonIDs, in: modelContext)
        let students = DataChecks.studentNames(ids: Set(misfiled.map(\.row.studentID)), in: modelContext)

        var lines = ["History rows on a different lesson than their presentation: \(misfiled.count)."]
        for item in misfiled.prefix(dataCheckLineLimit) {
            let studentID = item.row.studentID
            let student = students[DataChecks.normalized(studentID)].map { "[student id=\(studentID)] \($0)" }
                ?? "a student no longer on the roster (\(studentID))"
            lines.append(
                "- \(student): history row [historyRow id=\(citationID(item.row.id))] is on "
                    + "\(lessonLabel(item.row.lessonID, names: lessons)), but its presentation "
                    + "[presentation id=\(citationID(item.presentation.id))] "
                    + "(given \(dayString(item.presentation.presentedAt))) is "
                    + "\(lessonLabel(item.presentation.lessonID, names: lessons))"
            )
        }
        if misfiled.count > dataCheckLineLimit {
            lines.append("- and \(misfiled.count - dataCheckLineLimit) more")
        }
        lines.append(
            "Each still counts the child as having had the lesson it is filed under. Opening the presentation "
                + "in the app and saving it moves its rows to the presentation's lesson."
        )
        return lines.joined(separator: "\n")
    }

    private static func lessonLabel(_ lessonID: String, names: [String: String]) -> String {
        guard let name = names[DataChecks.normalized(lessonID)] else {
            return "a lesson no longer in the notebook (\(lessonID))"
        }
        return "[lesson id=\(lessonID)] \(name)"
    }

    private static func describeMismatchedAttendance(in modelContext: NSManagedObjectContext) -> String {
        let records = DataChecks.mismatchedAttendance(in: modelContext)
        guard !records.isEmpty else { return "Attendance marks with details that don't fit the mark: none." }
        let students = DataChecks.studentNames(ids: Set(records.map(\.studentID)), in: modelContext)
        var lines = ["Attendance marks with details that don't fit the mark: \(records.count)."]
        for record in records.prefix(dataCheckLineLimit) {
            let name = students[DataChecks.normalized(record.studentID)] ?? "a student no longer on the roster"
            lines.append(
                "- [attendance id=\(citationID(record.id))] \(name), \(dayString(record.date)): "
                    + record.status.displayName.lowercased()
            )
        }
        if records.count > dataCheckLineLimit {
            lines.append("- and \(records.count - dataCheckLineLimit) more")
        }
        lines.append(
            "Their mark stands; only the details that don't belong to it (a reason, a time) go. The next "
                + "change to the mark in the app puts each right."
        )
        return lines.joined(separator: "\n")
    }

    /// The library check (`LibraryChecks`), a block per check.
    static func describeLibrary(in modelContext: NSManagedObjectContext) -> String {
        let report = LibraryChecks.report(in: modelContext)
        var lines = ["Library check: \(report.total) thing(s) to look at."]
        for section in report.sections { lines.append(contentsOf: LibraryChecks.lines(for: section)) }
        if report.section(.albumOrder)?.findings.isEmpty == false {
            lines.append("Nothing was reordered; the strand order stands until the guide says to change it.")
        }
        return lines.joined(separator: "\n")
    }

    /// The last weekly sweep of lesson files no lesson uses, in plain words.
    static func describeLessonFileSweep(_ report: LessonFileOrphanSweep.Report?) -> String {
        guard let report else {
            return "Lesson files no lesson uses: not checked yet. The Mac's copy of the app looks once a week."
        }
        let heading = "Lesson files no lesson uses (checked \(dayString(report.ranAt)))"
        if report.heldBack {
            return heading + ": no lesson pointed at any file, so nothing was moved, to be safe."
        }
        guard report.unreferencedFiles > 0 else { return heading + ": none." }
        func files(_ count: Int) -> String { count == 1 ? "1 file" : "\(count) files" }
        func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
        var lines = [heading + ": \(files(report.unreferencedFiles)), \(size(report.unreferencedBytes))."]
        if report.trashedFiles > 0 {
            lines.append("Moved to the Trash: \(files(report.trashedFiles)), \(size(report.trashedBytes)).")
        }
        let waiting = report.unreferencedFiles - report.trashedFiles - report.notDownloaded
        if waiting > 0 {
            lines.append(
                "Waiting: \(files(waiting)). A file goes once no lesson has used it for a week and the notebook "
                    + "has caught up with iCloud, in case its lesson is still on its way."
            )
        }
        if report.notDownloaded > 0 {
            lines.append("Left alone: \(files(report.notDownloaded)) not downloaded to this Mac.")
        }
        return lines.joined(separator: "\n")
    }

    private static func describeEarlyBirthdays(in modelContext: NSManagedObjectContext) -> String {
        let students = DataChecks.earlyBirthdays(in: modelContext)
        guard !students.isEmpty else { return "Birthdays before 1900: none." }
        var lines = ["Birthdays before 1900: \(students.count)."]
        for student in students.prefix(dataCheckLineLimit) {
            lines.append(
                "- [student id=\(citationID(student.id))] \(student.fullName): birthday \(dayString(student.birthday))"
            )
        }
        if students.count > dataCheckLineLimit {
            lines.append("- and \(students.count - dataCheckLineLimit) more")
        }
        lines.append("Fix each in the child's profile: Edit, then set the birthday.")
        return lines.joined(separator: "\n")
    }
}

/// The checks behind `data_checks`, apart from their wording.
enum DataChecks {
    static let historyLessons = "history_lessons"
    static let earlyBirthdays = "early_birthdays"
    static let attendancePairs = "attendance_pairs"
    static let lessonFiles = "lesson_files"
    static let library = "library"

    /// Attendance records whose details don't fit their mark
    /// (`CDAttendanceRecord.hasMismatchedFields`), oldest day first.
    static func mismatchedAttendance(in context: NSManagedObjectContext) -> [CDAttendanceRecord] {
        context.safeFetch(CDFetchRequest(CDAttendanceRecord.self))
            .filter(\.hasMismatchedFields)
            .sorted {
                ($0.date ?? .distantPast, $0.id?.uuidString ?? "") < ($1.date ?? .distantPast, $1.id?.uuidString ?? "")
            }
    }

    /// A history row and the presentation it names, filed under different lessons.
    struct MisfiledHistoryRow {
        let row: CDLessonPresentation
        let presentation: CDLessonAssignment
    }

    /// History rows whose presentation (`presentationID`) is on another
    /// lesson, newest presentation first. Rows whose presentation is gone,
    /// or has no lesson, are not this check's business.
    static func misfiledHistoryRows(in context: NSManagedObjectContext) -> [MisfiledHistoryRow] {
        let rowRequest = CDFetchRequest(CDLessonPresentation.self)
        rowRequest.predicate = NSPredicate(format: "presentationID != nil AND presentationID != %@", "")
        let rows = context.safeFetch(rowRequest)
        let presentationIDs = Set(rows.compactMap { $0.presentationID.flatMap(UUID.init(uuidString:)) })
        guard !presentationIDs.isEmpty else { return [] }

        let presentationRequest = CDFetchRequest(CDLessonAssignment.self)
        presentationRequest.predicate = NSPredicate(format: "id IN %@", Array(presentationIDs))
        let presentations = Dictionary(
            context.safeFetch(presentationRequest).compactMap { assignment in
                assignment.id.map { ($0, assignment) }
            },
            uniquingKeysWith: { first, _ in first }
        )

        let misfiled = rows.compactMap { row -> MisfiledHistoryRow? in
            guard let id = row.presentationID.flatMap(UUID.init(uuidString:)),
                  let presentation = presentations[id],
                  !presentation.lessonID.isEmpty,
                  normalized(row.lessonID) != normalized(presentation.lessonID) else { return nil }
            return MisfiledHistoryRow(row: row, presentation: presentation)
        }
        return misfiled.sorted { lhs, rhs in
            let lhsGiven = lhs.presentation.presentedAt ?? .distantPast
            let rhsGiven = rhs.presentation.presentedAt ?? .distantPast
            if lhsGiven != rhsGiven { return lhsGiven > rhsGiven }
            return (lhs.row.id?.uuidString ?? "") < (rhs.row.id?.uuidString ?? "")
        }
    }

    /// The first year a birthday can plausibly fall in.
    static let earliestBirthdayYear = 1900

    /// Children whose birthday falls before 1 January 1900, by name.
    static func earlyBirthdays(in context: NSManagedObjectContext) -> [CDStudent] {
        guard let cutoff = AppCalendar.shared.date(
            from: DateComponents(year: earliestBirthdayYear, month: 1, day: 1)
        ) else { return [] }
        let request = CDFetchRequest(CDStudent.self)
        request.predicate = NSPredicate(format: "birthday != nil AND birthday < %@", cutoff as NSDate)
        return context.safeFetch(request).sorted {
            ($0.fullName, $0.id?.uuidString ?? "") < ($1.fullName, $1.id?.uuidString ?? "")
        }
    }

    /// Lesson names by normalized id.
    static func lessonNames(ids: Set<String>, in context: NSManagedObjectContext) -> [String: String] {
        let uuids = Array(Set(ids.compactMap(UUID.init(uuidString:))))
        guard !uuids.isEmpty else { return [:] }
        let request = CDFetchRequest(CDLesson.self)
        request.predicate = NSPredicate(format: "id IN %@", uuids)
        return Dictionary(
            context.safeFetch(request).compactMap { lesson in lesson.id.map { ($0.uuidString, lesson.name) } },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// Student full names by normalized id.
    static func studentNames(ids: Set<String>, in context: NSManagedObjectContext) -> [String: String] {
        let uuids = Array(Set(ids.compactMap(UUID.init(uuidString:))))
        guard !uuids.isEmpty else { return [:] }
        let request = CDFetchRequest(CDStudent.self)
        request.predicate = NSPredicate(format: "id IN %@", uuids)
        return Dictionary(
            context.safeFetch(request).compactMap { student in student.id.map { ($0.uuidString, student.fullName) } },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// An id string as `UUID.uuidString` writes it, so case can't hide a match.
    static func normalized(_ id: String) -> String {
        UUID(uuidString: id)?.uuidString ?? id
    }
}
