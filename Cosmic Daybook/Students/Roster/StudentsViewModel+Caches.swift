import CoreData
import Foundation

// The roster's table caches, and the change flags that decide when they rebuild.
//
// The table caches (days since last lesson, next-lesson names, latest
// observation dates) read lessons, presented assignments, notes and note
// links; an attendance tap moves none of those, so it reloads attendance
// alone unless one of them changed too. Both are watched with
// `ManagedObjectChangeFlag`, which sees every edit — the count tokens they
// replaced missed edits that left a count unchanged (a scheduled lesson
// marked presented, a renamed lesson).

extension StudentsViewModel {

    /// The day, and the counter epoch the school-day counts clamp to.
    struct TableCacheStamp: Equatable {
        let day: Date
        let epoch: Date?

        init(calendar: Calendar) {
            day = calendar.startOfDay(for: Date())
            epoch = SchoolYearCounters.epoch
        }
    }

    /// What `computeDaysSinceLastLessonCache` and `buildTableCaches` read:
    /// the students, lessons, presented and scheduled assignments, notes and
    /// their links, and the school calendar the day count uses.
    nonisolated static let tableCacheInputEntities: Set<String> = [
        "Student", "Lesson", "LessonAssignment", "Note", "NoteStudentLink",
        "NonSchoolDay", "SchoolDayOverride"
    ]

    /// Everything a roster signal is read from: the table-cache inputs plus attendance.
    nonisolated static let signalInputEntities: Set<String> = tableCacheInputEntities.union(["AttendanceRecord"])

    // MARK: - Change flags

    func attendanceFlag(for context: NSManagedObjectContext) -> ManagedObjectChangeFlag {
        if let existing = attendanceInputs, existing.watches(context) { return existing }
        let flag = ManagedObjectChangeFlag(entityNames: ["AttendanceRecord"], context: context)
        attendanceInputs = flag
        return flag
    }

    func tableCacheFlag(for context: NSManagedObjectContext) -> ManagedObjectChangeFlag {
        if let existing = tableCacheInputs, existing.watches(context) { return existing }
        let flag = ManagedObjectChangeFlag(entityNames: Self.tableCacheInputEntities, context: context)
        tableCacheInputs = flag
        return flag
    }

    // MARK: - Next lessons

    /// Each student's next lesson: the lesson of her earliest scheduled
    /// presentation. `CDStudent.nextLessons`, which this read before, is
    /// written only by a restore, so the column was empty or stale (bug hunt
    /// 2026-10-12, under #58). The attribute stays in the model.
    static func nextLessonNames(
        for studentIDs: Set<UUID>, in context: NSManagedObjectContext
    ) -> [UUID: String] {
        guard !studentIDs.isEmpty else { return [:] }
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(
            format: "stateRaw == %@ AND scheduledFor != nil", LessonAssignmentState.scheduled.rawValue
        )
        request.sortDescriptors = [NSSortDescriptor(key: "scheduledFor", ascending: true)]
        var nextLessonID: [UUID: UUID] = [:]
        for assignment in context.safeFetch(request) {
            guard let lessonID = assignment.lessonIDUUID else { continue }
            for studentID in assignment.resolvedStudentIDs
            where studentIDs.contains(studentID) && nextLessonID[studentID] == nil {
                nextLessonID[studentID] = lessonID
            }
            if nextLessonID.count == studentIDs.count { break }
        }
        let lessonIDs = Set(nextLessonID.values)
        guard !lessonIDs.isEmpty else { return [:] }
        let lessonRequest = CDFetchRequest(CDLesson.self)
        lessonRequest.predicate = NSPredicate(format: "id IN %@", Array(lessonIDs))
        let names: [UUID: String] = Dictionary(
            context.safeFetch(lessonRequest).compactMap { lesson in lesson.id.map { ($0, lesson.name) } },
            uniquingKeysWith: { first, _ in first }
        )
        return nextLessonID.compactMapValues { names[$0] }
    }

    // MARK: - Latest observations

    /// Each student's latest observation: a note about her by the one "about
    /// her" rule (`CDNote.studentsAbout(among:_:)` with `NoteAudience.herOwn`:
    /// her own notes and the group notes whose scope names her), dated when it
    /// was written (`createdAt`). The scope decides, not the student links: a
    /// group note whose links are missing still counts, and a link left behind
    /// by an older re-scope doesn't (domain logic review R9). An edit isn't a
    /// new observation, so a typo fix doesn't move "last observed", and a note
    /// the app wrote itself (`CDNote.isAppWritten`, the rollover's) isn't one
    /// at all (A11).
    ///
    /// With no unsaved changes, her own notes are read as two columns per row
    /// (a dictionary fetch cannot see unsaved changes) and only the group
    /// notes as objects; otherwise every scoped note is read as an object, so
    /// the answer is the same either way.
    static func latestObservationDates(
        for studentIDs: Set<UUID>, in context: NSManagedObjectContext
    ) -> [UUID: Date] {
        var latest: [UUID: Date] = [:]
        func credit(_ studentID: UUID?, _ date: Date?) {
            guard let studentID, studentIDs.contains(studentID), let date else { return }
            latest[studentID] = max(latest[studentID] ?? .distantPast, date)
        }
        func credit(_ note: CDNote) {
            guard !note.isAppWritten else { return }
            for id in note.studentsAbout(among: studentIDs, .herOwn) { credit(id, note.createdAt) }
        }

        if !context.hasChanges, let noteRows = directNoteRows(in: context) {
            for row in noteRows {
                credit(row["student"] as? UUID, row["createdAt"] as? Date)
            }
            for group in groupNotes(in: context) { credit(group) }
            return latest
        }

        let noteRequest = CDFetchRequest(CDNote.self)
        noteRequest.predicate = CDNote.aboutSomeChildPredicate
        for row in context.safeFetch(noteRequest) { credit(row) }
        return latest
    }

    private static func column(
        _ keyPath: String, as name: String, type: NSAttributeType
    ) -> NSExpressionDescription {
        let description = NSExpressionDescription()
        description.name = name
        description.expression = NSExpression(forKeyPath: keyPath)
        description.expressionResultType = type
        return description
    }

    static func directNoteRows(in context: NSManagedObjectContext) -> [NSDictionary]? {
        let request = NSFetchRequest<NSDictionary>(entityName: "Note")
        request.resultType = .dictionaryResultType
        request.predicate = NSPredicate(
            format: "searchIndexStudentID != nil AND (reportedBy == nil OR reportedBy != %@)",
            CDNote.appReporter
        )
        request.propertiesToFetch = [
            column("searchIndexStudentID", as: "student", type: .UUIDAttributeType),
            column("createdAt", as: "createdAt", type: .dateAttributeType)
        ]
        return try? context.fetch(request)
    }

    /// The notes about two or more children, not the app's own: their
    /// children are in the scope blob, which only the object can read.
    static func groupNotes(in context: NSManagedObjectContext) -> [CDNote] {
        let request = CDFetchRequest(CDNote.self)
        request.predicate = NSPredicate(
            format: "scopeIsAll == NO AND searchIndexStudentID == nil AND (reportedBy == nil OR reportedBy != %@)",
            CDNote.appReporter
        )
        return context.safeFetch(request)
    }
}

// MARK: - Days since last lesson
// The one rule is `DaysSinceLastLesson`: given presentations of the last year,
// Parsha lessons aside, in school days. Today's "need a lesson" count uses it too.

extension StudentsViewModel {

    /// The window Today's floor reads (`TodayViewModel.presentedWindowFloor`):
    /// `DaysSinceLastLesson.presentedInWindowPredicate`.
    nonisolated static func presentedInWindowPredicate(since cutoff: Date) -> NSPredicate {
        DaysSinceLastLesson.presentedInWindowPredicate(since: cutoff)
    }

    /// School days since each student's last given lesson, or -1 for a child
    /// with none in the last year.
    static func computeDaysSinceLastLessonCache(
        for students: [CDStudent],
        using viewContext: NSManagedObjectContext,
        calendar: Calendar
    ) -> [UUID: Int] {
        let now = Date()
        let lastLessons = DaysSinceLastLesson.lastLessons(in: viewContext, now: now, calendar: calendar)
        var result: [UUID: Int] = [:]
        for student in students {
            guard let studentID = student.id else { continue }
            if let last = lastLessons[studentID] {
                result[studentID] = DaysSinceLastLesson.schoolDays(since: last.date, asOf: now, using: viewContext)
            } else {
                result[studentID] = -1
            }
        }
        return result
    }
}
