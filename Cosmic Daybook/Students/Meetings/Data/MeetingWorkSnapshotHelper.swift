import CoreData
import Foundation

// MARK: - Meeting Work Snapshot Helper

/// Helper for computing work statistics for student meetings.
enum MeetingWorkSnapshotHelper {

    // MARK: - Types

    struct WorkStats {
        let open: [CDWorkModel]
        let overdue: [CDWorkModel]
        let recentCompleted: [CDWorkModel]
    }

    // MARK: - Stuck

    /// Whether open work is stuck: gone `overdueDays` school days (the guide's
    /// Work Age setting) without a touch, by the one clock every screen reads
    /// (`WorkNeglect`), and not resting. A meeting used to count calendar
    /// days since the work was made, so work practiced yesterday was stuck
    /// and a rest that had just ended read as a month of neglect (domain
    /// logic review 2026-11-20, R13). A report takes weeks, so it never is.
    ///
    /// - Parameter reviewed: the meeting has just decided on this item. Its
    ///   own log is a touch, so the item is read as it stood before today
    ///   (resting or not), and stays in the list it was decided in.
    static func isStuck(
        _ work: CDWorkModel, overdueDays: Int, reviewed: Bool = false, now: Date = Date()
    ) -> Bool {
        guard !ReportStages.isReport(work), let context = work.managedObjectContext else { return false }
        guard reviewed else {
            return WorkNeglect.hasGoneQuiet(work, for: overdueDays, using: context, asOf: now)
        }
        return WorkNeglect.quietDays(
            for: work, using: context, asOf: now, before: AppCalendar.startOfDay(now)
        ) >= overdueDays
    }

    // MARK: - Work Statistics

    /// Computes work statistics for a student: her work by the one ownership
    /// rule (`WorkOwnership`), so project work she shares counts though
    /// another child owns the row.
    static func computeWorkStats(
        for studentID: UUID,
        allWorkModels: [CDWorkModel],
        workOverdueDays: Int
    ) -> WorkStats {
        computeWorkStats(
            for: studentID, rows: allWorkModels, ownership: WorkOwnership.Reader(rows: allWorkModels),
            workOverdueDays: workOverdueDays
        )
    }

    /// `computeWorkStats` over `rows` with the ownership rule already read
    /// (`ownership`), for a caller that read only the child's rows and the
    /// rows beside them (`snapshot(for:)`).
    static func computeWorkStats(
        for studentID: UUID,
        rows: [CDWorkModel],
        ownership: WorkOwnership.Reader,
        workOverdueDays: Int
    ) -> WorkStats {
        let workModelsForStudent = rows.filter { ownership.isWork($0, of: studentID) }

        let notComplete = workModelsForStudent.filter { $0.status.isOpen }

        let overdueWork = notComplete.filter { isStuck($0, overdueDays: workOverdueDays) }

        let overdueIDs = Set(overdueWork.compactMap(\.id))
        let openWork = notComplete.filter { work in
            guard let id = work.id else { return true }
            return !overdueIDs.contains(id)
        }

        let recentThreshold = AppCalendar.shared.date(byAdding: .day, value: -7, to: Date()) ?? Date.distantPast
        let recentCompleted = workModelsForStudent.filter {
            $0.status.isClosed && ($0.completedAt ?? .distantPast) >= recentThreshold
        }

        return WorkStats(open: openWork, overdue: overdueWork, recentCompleted: recentCompleted)
    }

    // MARK: - One child's snapshot (the Meetings tab)

    /// What the student page's Meetings tab shows about her work and
    /// lessons, read once per change rather than on every redraw.
    struct StudentSnapshot {
        var stats = WorkStats(open: [], overdue: [], recentCompleted: [])
        /// The rows she owns, newest first (what Insights reads).
        var ownedRows: [CDWorkModel] = []
        /// Lessons given since her last meeting, newest first.
        var lessonsSince: [CDLessonAssignment] = []
    }

    /// The work rows that name her, as owner or participant, newest first.
    /// The tab used to read every work row in the notebook to find these.
    static func workRows(of studentID: UUID, in context: NSManagedObjectContext) -> [CDWorkModel] {
        let key = studentID.uuidString
        let request = CDFetchRequest(CDWorkModel.self)
        request.predicate = NSPredicate(format: "studentID ==[c] %@ OR ANY participants.studentID ==[c] %@", key, key)
        request.sortDescriptors = [NSSortDescriptor(keyPath: \CDWorkModel.createdAt, ascending: false)]
        request.relationshipKeyPathsForPrefetching = ["participants"]
        return context.safeFetch(request)
    }

    /// Her snapshot: her work by the one ownership rule, over her rows and
    /// the rows on the lessons where one names several children (which tell
    /// a classmate's copy from a row she shares, `WorkOwnership.Reader`),
    /// and her presentations given since her last meeting. Nothing of the
    /// rest of the class is read.
    static func snapshot(
        for studentID: UUID,
        lastMeetingDate: Date?,
        workOverdueDays: Int,
        in context: NSManagedObjectContext
    ) -> StudentSnapshot {
        let rows = workRows(of: studentID, in: context)
        let stats = computeWorkStats(
            for: studentID, rows: rows, ownership: WorkOwnership.Reader(covering: rows, in: context),
            workOverdueDays: workOverdueDays
        )
        let cutoff = SchoolYearCounters.countFrom(lastMeetingDate ?? Date.distantPast)
        let presented = StudentAssignmentsFetch.assignments(
            of: studentID,
            matching: lessonsSincePredicate(cutoff: cutoff),
            sortedBy: [NSSortDescriptor(keyPath: \CDLessonAssignment.presentedAt, ascending: false)],
            in: context
        )
        return StudentSnapshot(
            stats: stats,
            ownedRows: rows.filter { $0.studentID == studentID.uuidString },
            lessonsSince: lessonsSinceLastMeeting(
                for: studentID, lastMeetingDate: lastMeetingDate, allLessonAssignments: presented
            )
        )
    }

    // MARK: - Lessons Since Last Meeting

    /// Returns lessons given since the last meeting.
    ///
    /// - Parameters:
    ///   - studentID: CDStudent ID
    ///   - lastMeetingDate: Date of the last meeting (nil if no meetings)
    ///   - allLessonAssignments: All lesson assignments
    /// - Returns: Array of CDLessonAssignment given since the last meeting
    static func lessonsSinceLastMeeting(
        for studentID: UUID,
        lastMeetingDate: Date?,
        allLessonAssignments: [CDLessonAssignment]
    ) -> [CDLessonAssignment] {
        let studentIDString = studentID.uuidString
        // The cutoff is clamped to the school-year counter epoch, so "since the last meeting"
        // never reaches back past the first day of school (see `SchoolYearCounters`).
        let cutoffDay = sinceDay(SchoolYearCounters.countFrom(lastMeetingDate ?? Date.distantPast))

        return allLessonAssignments.filter { la in
            // Check if this student is in the lesson
            guard la.studentIDs.contains(studentIDString) else { return false }

            // Check if lesson was given on or after the last meeting's day
            if let presentedAt = la.presentedAt {
                return presentedAt >= cutoffDay
            }
            // Also check if it was marked as presented on or after that day
            if la.isPresented {
                return (la.createdAt ?? .distantPast) >= cutoffDay
            }

            return false
        }
    }

    /// Lessons since a meeting count by day: a given lesson is often stored
    /// at the start of its day, so one given later on the meeting's day read
    /// as before the meeting and was left out (bug hunt 2026-10-10, Part 2
    /// #71). A lesson given earlier that day counts too.
    private static func sinceDay(_ cutoff: Date) -> Date {
        AppCalendar.startOfDay(cutoff)
    }

    // MARK: - One child's meeting (Meetings workflow)

    /// The meeting's work lists, from the child's own work rows.
    struct SessionWork {
        /// Open work gone quiet for the overdue setting (`isStuck`): each needs a decision.
        let stuck: [CDWorkModel]
        let open: [CDWorkModel]
        /// Her reports, open or resting, in a section of their own: a report
        /// takes weeks, so it's never stuck (2026-10-30).
        var reports: [CDWorkModel] = []
    }

    /// Splits a child's work into stuck, open and reports. An item reviewed
    /// in this meeting stays in its list after its status closes it (or it
    /// is set resting), so the card shows the choice that was made. Work
    /// resting from an earlier decision isn't stuck: it waits with the open
    /// work.
    static func sessionWork(
        _ work: [CDWorkModel],
        workOverdueDays: Int,
        reviewed: Set<UUID>,
        now: Date = Date()
    ) -> SessionWork {
        let isReviewed = { (item: CDWorkModel) in item.id.map(reviewed.contains) ?? false }
        let visible = work.filter { $0.status.isOpen || isReviewed($0) }
        let reports = visible.filter(ReportStages.isReport)
        let shown = visible.filter { !ReportStages.isReport($0) }
        let stuck = shown.filter {
            isStuck($0, overdueDays: workOverdueDays, reviewed: isReviewed($0), now: now)
        }
        let stuckIDs = Set(stuck.compactMap(\.id))
        return SessionWork(
            stuck: stuck,
            open: shown.filter { work in work.id.map { !stuckIDs.contains($0) } ?? true },
            reports: reports.sorted { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }
        )
    }

    /// The fetch for presentations given on or after `cutoff`'s day, the same
    /// rule as `lessonsSinceLastMeeting`; who was in them is checked in memory
    /// (`studentIDs` is an encoded list a predicate can't read).
    static func lessonsSincePredicate(cutoff: Date) -> NSPredicate {
        let day = sinceDay(cutoff) as NSDate
        return NSPredicate(
            format: "presentedAt >= %@ OR (presentedAt == nil AND stateRaw == %@ AND createdAt >= %@)",
            day, LessonAssignmentState.presented.rawValue, day
        )
    }
}
