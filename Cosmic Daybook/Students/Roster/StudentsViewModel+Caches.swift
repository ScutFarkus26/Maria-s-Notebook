import CoreData
import Foundation

// The roster's table caches, and the change flags that decide when they rebuild.
//
// The table caches (last lessons, latest observation dates, meetings) read
// lessons, presented assignments, notes and note links, and meetings; an
// attendance tap moves none of those, so it reloads attendance alone unless
// one of them changed too. Both are watched with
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

    /// What `buildTableCaches` reads:
    /// the students, lessons, presented and scheduled assignments, notes and
    /// their links, the school calendar the day count uses, and meetings held
    /// and booked.
    nonisolated static let tableCacheInputEntities: Set<String> = [
        "Student", "Lesson", "LessonAssignment", "LessonPresentation", "Note", "NoteStudentLink",
        "NonSchoolDay", "SchoolDayOverride",
        // Her last held meeting (`MeetingRhythm`), and her next booked one.
        "StudentMeeting", "ScheduledMeeting"
    ]

    /// Everything a roster signal is read from: the table-cache inputs and attendance.
    nonisolated static let signalInputEntities: Set<String> = tableCacheInputEntities
        .union(["AttendanceRecord"])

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

// MARK: - Last lessons

extension StudentsViewModel {

    /// Each child's last given lesson of the last year, with its name and
    /// area: the given presentations in `DaysSinceLastLesson`'s reads, then
    /// one fetch of the lessons they name. A child with none has no entry.
    static func lastLessons(
        for studentIDs: Set<UUID>,
        using context: NSManagedObjectContext,
        calendar: Calendar,
        now: Date = Date()
    ) -> [UUID: StudentSignals.LastLesson] {
        let given = DaysSinceLastLesson.lastLessons(in: context, now: now, calendar: calendar)
            .filter { studentIDs.contains($0.key) }
        let lessonIDs = Set(given.values.compactMap(\.lessonID))
        var lessons: [UUID: CDLesson] = [:]
        if !lessonIDs.isEmpty {
            let request = CDFetchRequest(CDLesson.self)
            request.predicate = NSPredicate(format: "id IN %@", Array(lessonIDs))
            for lesson in context.safeFetch(request) {
                if let id = lesson.id, lessons[id] == nil { lessons[id] = lesson }
            }
        }
        // Many children share a day: count each day's school days once.
        var schoolDaysByDate: [Date: Int] = [:]
        return given.mapValues { last in
            let lesson = last.lessonID.flatMap { lessons[$0] }
            let days = schoolDaysByDate[last.date] ?? DaysSinceLastLesson.schoolDays(
                since: last.date, asOf: now, using: context
            )
            schoolDaysByDate[last.date] = days
            return StudentSignals.LastLesson(
                name: lesson?.name, area: lesson?.area ?? "", date: last.date, schoolDays: days
            )
        }
    }
}

// MARK: - Open work

extension StudentsViewModel {

    /// What the open-work counts read: work rows and the children on them.
    /// Each child's earliest booked meeting from today through
    /// `RosterSignalRules.soonDays` days on, group bookings included: one
    /// fetch for the class.
    static func bookedMeetingDays(
        for studentIDs: Set<UUID>, in context: NSManagedObjectContext, calendar: Calendar, today: Date = Date()
    ) -> [UUID: Date] {
        let start = calendar.startOfDay(for: today)
        guard let end = calendar.date(byAdding: .day, value: RosterSignalRules.soonDays + 1, to: start) else {
            return [:]
        }
        let request = CDFetchRequest(CDScheduledMeeting.self)
        request.predicate = NSPredicate(format: "date >= %@ AND date < %@", start as CVarArg, end as CVarArg)
        var days: [UUID: Date] = [:]
        for meeting in context.safeFetch(request) {
            guard let day = meeting.date else { continue }
            for id in meeting.allStudentIDs.compactMap(UUID.init(uuidString:)) where studentIDs.contains(id) {
                if let known = days[id], known <= day { continue }
                days[id] = day
            }
        }
        return days
    }
}
