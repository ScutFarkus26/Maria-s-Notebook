import Foundation
import CoreData

@Observable
final class StudentYearPlanViewModel {

    private(set) var entries: [CDYearPlanEntry] = []
    private(set) var lessonsByID: [String: CDLesson] = [:]

    /// Which of this child's intentions the presentation record already
    /// answers. Read once per `load` — see `YearPlanSatisfaction`.
    private(set) var satisfaction: YearPlanSatisfaction = .none

    /// Targets still ahead that sit on days the school is closed. The guide has
    /// nothing to do about these by hand — the calendar moved under the plan —
    /// so they are the second reason to offer Readjust. Counted at load, not in
    /// `body`.
    private(set) var closedDayCount: Int = 0

    /// The first day of the school year containing today. Read once per `load`
    /// and handed to every pace question below: `isBehindPace` is evaluated per
    /// calendar cell per render, and the boundary cannot change mid-pass.
    private(set) var yearStart: Date = YearPlanStaleness.currentYearStart()

    private var itemsByCell: [CellID: [YearPlanCalendarItem]] = [:]

    func items(for cellID: CellID) -> [YearPlanCalendarItem] {
        itemsByCell[cellID] ?? []
    }

    func load(studentID: UUID?, context: NSManagedObjectContext) {
        guard let studentID else { return }
        let studentIDString = studentID.uuidString
        yearStart = YearPlanStaleness.currentYearStart()

        // 1. Fetch Year Plan entries for this student
        let entryReq = CDFetchRequest(CDYearPlanEntry.self)
        entryReq.predicate = NSPredicate(format: "studentID == %@", studentIDString)
        entryReq.sortDescriptors = [NSSortDescriptor(key: "plannedDate", ascending: true)]
        entries = context.safeFetch(entryReq)
        satisfaction = YearPlanSatisfaction.index(forStudents: [studentIDString], in: context)

        // 2. Her scheduled or presented assignments
        let studentAssignments = Self.assignments(for: studentIDString, in: context)

        // 3. Put the entries right against them and their lessons before
        // drawing (`YearPlanEntryRepair`), then re-read them in date order.
        lessonsByID = Self.lessons(withIDs: Set(entries.map(\.lessonID)), in: context)
        if repairEntries(against: studentAssignments, in: context) {
            entries = context.safeFetch(entryReq)
        }

        // Exclude assignments already represented by a promoted Year Plan entry
        let promotedIDs = Set(entries.compactMap(\.promotedAssignmentID))
        let unlinkedAssignments = studentAssignments.filter { assignment in
            guard let assignmentID = assignment.id?.uuidString else { return false }
            return !promotedIDs.contains(assignmentID)
        }
        let assignmentLessonIDs = Set(unlinkedAssignments.map(\.lessonID)).subtracting(lessonsByID.keys)
        lessonsByID.merge(Self.lessons(withIDs: assignmentLessonIDs, in: context)) { first, _ in first }

        // 4. Build unified cell lookup
        itemsByCell = buildCells(
            assignments: unlinkedAssignments,
            linkedDates: Self.presentationDays(of: studentAssignments, promotedIDs: promotedIDs)
        )
        closedDayCount = closedDayEntries(in: context).count
        countPace()
    }

    /// Her assignments that are on the calendar or given.
    private static func assignments(
        for studentID: String, in context: NSManagedObjectContext
    ) -> [CDLessonAssignment] {
        let assignmentReq = CDFetchRequest(CDLessonAssignment.self)
        assignmentReq.predicate = NSPredicate(
            format: "scheduledFor != nil OR presentedAt != nil"
        )
        return context.safeFetch(assignmentReq).filter {
            $0.studentIDs.contains(studentID)
        }
    }

    private static func lessons(
        withIDs ids: Set<String>, in context: NSManagedObjectContext
    ) -> [String: CDLesson] {
        var lookup: [String: CDLesson] = [:]
        for idStr in ids where !idStr.isEmpty {
            if let uuid = UUID(uuidString: idStr),
               let lesson = context.object(CDLesson.self, id: uuid) {
                lookup[idStr] = lesson
            }
        }
        return lookup
    }

    /// The day each linked presentation is on or was given, by its id: a
    /// promoted entry is drawn there, where the calendar shows it, rather
    /// than on the day it was first promoted for (bug hunt 2026-11-03 #20).
    private static func presentationDays(
        of assignments: [CDLessonAssignment], promotedIDs: Set<String>
    ) -> [String: Date] {
        var days: [String: Date] = [:]
        for assignment in assignments {
            guard let id = assignment.id?.uuidString, promotedIDs.contains(id),
                  let date = assignment.scheduledFor ?? assignment.presentedAt else { continue }
            days[id] = date
        }
        return days
    }

    /// The load's repair, saved when it changed anything. When the context
    /// already holds someone else's unsaved change, the repaired values wait
    /// for that save rather than a load saving it for them. Returns whether
    /// any entry changed.
    private func repairEntries(
        against assignments: [CDLessonAssignment], in context: NSManagedObjectContext
    ) -> Bool {
        let wasClean = !context.hasChanges
        let repaired = YearPlanEntryRepair.repair(
            entries, lessonsByID: lessonsByID, assignments: assignments,
            existingAssignmentIDs: YearPlanEntryRepair.existingAssignmentIDs(linkedFrom: entries, in: context)
        )
        guard repaired > 0 else { return false }
        if wasClean { context.safeSave() }
        return true
    }

    /// Planned targets from today on that sit on days the school is closed:
    /// the ones Readjust moves. Promoted entries are real assignments it
    /// leaves alone, and a target already past isn't one still ahead, so
    /// counting either kept the warning up after Readjust (bug hunt
    /// 2026-10-12 #53).
    private func closedDayEntries(in context: NSManagedObjectContext) -> [CDYearPlanEntry] {
        let today = AppCalendar.startOfDay(Date())
        return entries.filter { entry in
            guard entry.isPlanned, !entry.isSatisfied(by: satisfaction),
                  let date = entry.plannedDate, AppCalendar.startOfDay(date) >= today
            else { return false }
            return YearPlanPacing.fallsOnClosedDay(entry, in: context)
        }
    }

    /// Lays the entries and the assignments nothing links to onto calendar
    /// days, a promoted entry on its presentation's day (`linkedDates`). Each
    /// item's display status is resolved here, once, because
    /// `YearPlanSatisfaction` reads the store and the calendar asks for it per
    /// cell per render.
    private func buildCells(
        assignments: [CDLessonAssignment], linkedDates: [String: Date]
    ) -> [CellID: [YearPlanCalendarItem]] {
        let cal = AppCalendar.shared
        var cellLookup: [CellID: [YearPlanCalendarItem]] = [:]

        func cellID(for date: Date) -> CellID {
            CellID(
                year: cal.component(.year, from: date),
                month: cal.component(.month, from: date),
                day: cal.component(.day, from: date)
            )
        }

        for entry in entries {
            let linked = entry.isPromoted ? entry.promotedAssignmentID.flatMap { linkedDates[$0] } : nil
            guard let date = linked ?? entry.plannedDate, let entryID = entry.id else { continue }
            cellLookup[cellID(for: date), default: []].append(
                YearPlanCalendarItem(
                    id: entryID,
                    lessonID: entry.lessonID,
                    date: date,
                    kind: .planEntry(entry),
                    satisfaction: satisfaction,
                    yearStart: yearStart
                )
            )
        }

        for assignment in assignments {
            let date = assignment.scheduledFor ?? assignment.presentedAt
            guard let date, let assignmentID = assignment.id else { continue }
            cellLookup[cellID(for: date), default: []].append(
                YearPlanCalendarItem(
                    id: assignmentID,
                    lessonID: assignment.lessonID,
                    date: date,
                    kind: .assignment(assignment),
                    yearStart: yearStart
                )
            )
        }

        return cellLookup
    }

    /// Remove on the calendar: the entry is skipped, never deleted, as
    /// everywhere else a year-plan intention is retired (Claude's tools, a
    /// departure), so it still reads back and Add Sequence can plan it again
    /// in place (domain-logic review A16).
    func removeEntry(_ entry: CDYearPlanEntry, context: NSManagedObjectContext) {
        guard !entry.isDeleted, entry.status != .skipped else { return }
        entry.status = .skipped
        entry.modifiedAt = Date()
        context.safeSave()
    }

    /// Reschedules an entry and cascades the shift to all subsequent planned entries
    /// in the same sequence, maintaining spacing (`YearPlanPacing.reschedule`, the
    /// move Claude's `update_year_plan_entry` makes too).
    ///
    /// A drop onto a day the school is closed lands on the next open day — the
    /// guide is asking for "about here", and no lesson is given on Rosh Hashana.
    func rescheduleWithCascade(
        _ entry: CDYearPlanEntry,
        to newDate: Date,
        studentID: UUID,
        context: NSManagedObjectContext
    ) {
        YearPlanPacing.reschedule(entry, to: newDate, in: context)
        context.safeSave()
        load(studentID: studentID, context: context)
    }

    /// Finds a CDYearPlanEntry by ID from the loaded entries.
    func entry(byID id: UUID) -> CDYearPlanEntry? {
        entries.first { $0.id == id }
    }

    /// The label a carried-over chip names, e.g. "2025–2026".
    var previousYearLabel: String {
        YearPlanStaleness.previousSchoolYear().label
    }

    // MARK: - Pace, counted at load

    /// Entries planned for a day already past: behind pace.
    private(set) var behindPaceCount = 0

    /// Entries whose target fell in a school year that has ended. Not debt —
    /// the header says so in its own words, and Readjust re-lays them.
    private(set) var carriedOverCount = 0

    /// Entries still ahead of this child: pencilled in or on the calendar, and
    /// not answered by a lesson already given. The number the pace summary
    /// counts, and the gate on showing it at all.
    private(set) var openEntryCount = 0

    /// Average spacing in days between consecutive planned entries.
    private(set) var averageSpacingDays: Double?

    /// Number of consecutive entries that are compressed (spacing < 2 days).
    private(set) var compressedCount = 0

    /// Counts the pace summary once per `load`, as `closedDayCount` is: the
    /// tab used to recount every entry on each draw, popovers included (state
    /// layer review 2026-11-22, item 15). Every change the tab makes reloads.
    private func countPace() {
        let start = yearStart
        behindPaceCount = entries.filter { $0.isBehindPace(satisfiedBy: satisfaction, schoolYearStart: start) }.count
        carriedOverCount = entries.filter { entry in
            entry.isCarriedOver(yearStart: start) && !entry.isSatisfied(by: satisfaction)
        }.count

        // The entries every pace measurement is taken over.
        let stillAhead = entries.filter {
            ($0.isPlanned || $0.isPromoted) && !$0.isSatisfied(by: satisfaction)
        }
        openEntryCount = stillAhead.count

        let planned = stillAhead.compactMap(\.plannedDate).sorted()
        guard planned.count >= 2 else {
            averageSpacingDays = nil
            compressedCount = 0
            return
        }
        let cal = AppCalendar.shared
        var totalDays = 0
        var compressed = 0
        for idx in 1..<planned.count {
            let days = cal.dateComponents([.day], from: planned[idx - 1], to: planned[idx]).day ?? 0
            totalDays += days
            if days < 2 { compressed += 1 }
        }
        averageSpacingDays = Double(totalDays) / Double(planned.count - 1)
        compressedCount = compressed
    }
}
