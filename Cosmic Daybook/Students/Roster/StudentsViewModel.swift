import Foundation
import CoreData
import SwiftUI

/// The roster screen's per-child signals and its filter/sort rules.
///
/// The students themselves come from `RosterStore` (already live and
/// observable), so this model never fetches the Student table: it filters and
/// sorts the store's array in memory. What it caches is what the store does
/// not know, each read for the whole class in a handful of fetches, never per
/// row: today's attendance, the lesson and observation facts behind each row
/// (`StudentsViewModel+Caches`), and the open work. Each is rebuilt only when
/// one of its own inputs changed, or the day turned over.
@Observable
final class StudentsViewModel {
    // MARK: - Caches

    /// Today's mark per child, from today's attendance rows.
    private(set) var presenceByStudent: [UUID: StudentSignals.Presence] = [:]
    /// True once anyone has a mark today; until then the roster says
    /// attendance hasn't been taken instead of showing everyone unmarked.
    private(set) var attendanceTaken = false
    /// Whether today is a school day, read with today's attendance.
    private(set) var isSchoolDayToday = true
    /// Each child's last given lesson in the last year.
    private(set) var cachedLastLessons: [UUID: StudentSignals.LastLesson] = [:]
    /// Each child's next lesson (`StudentUpNext`).
    private(set) var cachedNextLessons: [UUID: StudentUpNext.NextLesson] = [:]
    private(set) var cachedLastObservationDates: [UUID: Date] = [:]
    /// Each child's open work, by the one ownership rule.
    private(set) var cachedOpenWorkCounts: [UUID: Int] = [:]
    /// Each child's meeting standing (`MeetingRhythm`).
    private(set) var cachedMeetingStatuses: [UUID: MeetingRhythmStatus] = [:]
    /// Whether the next-lesson column reads the Up next line; off in the
    /// Sample Class, as the line's marks are app-wide (`StudentUpNext`).
    @ObservationIgnored var readsUpNext = true

    // MARK: - Change Detection (see StudentsViewModel+Caches.swift)

    /// Flips when an attendance row changes.
    @ObservationIgnored var attendanceInputs: ManagedObjectChangeFlag?
    /// The day today's attendance was last loaded for.
    @ObservationIgnored private(set) var attendanceLoadedFor: Date?
    /// Attendance loads actually run (for tests pinning the gate).
    @ObservationIgnored private(set) var attendanceLoadCount = 0
    /// Flips when anything the table caches read changes (see `tableCacheInputEntities`).
    @ObservationIgnored var tableCacheInputs: ManagedObjectChangeFlag?
    /// The day and counter epoch the table caches were last built under.
    @ObservationIgnored private(set) var tableCachesBuiltFor: TableCacheStamp?
    /// Full table-cache builds actually run (for tests pinning the gate).
    @ObservationIgnored private(set) var tableCacheBuildCount = 0
    /// Flips when a work row or its children change (`workInputEntities`).
    @ObservationIgnored var workInputs: ManagedObjectChangeFlag?
    /// Whether the open work has been counted since its last change.
    @ObservationIgnored private(set) var workCounted = false
    /// Open-work counts actually run (for tests pinning the gate).
    @ObservationIgnored private(set) var workLoadCount = 0
    /// The refresh waiting out a burst of saves (`requestRefresh`).
    @ObservationIgnored private var pendingRefresh: Task<Void, Never>?

    // MARK: - Signals

    func signals(for studentID: UUID?) -> StudentSignals {
        guard let studentID else { return StudentSignals() }
        return StudentSignals(
            presence: presenceByStudent[studentID] ?? .unmarked,
            lastLesson: cachedLastLessons[studentID],
            lastObserved: cachedLastObservationDates[studentID],
            nextLesson: cachedNextLessons[studentID],
            openWorkCount: cachedOpenWorkCounts[studentID] ?? 0,
            meeting: cachedMeetingStatuses[studentID]
        )
    }

    /// The header's and the level filter's numbers over `enrolled`.
    func counts(for enrolled: [CDStudent]) -> RosterCounts {
        RosterCounts.make(
            enrolled: enrolled,
            presence: { self.presenceByStudent[$0] ?? .unmarked },
            attendanceTaken: attendanceTaken,
            isSchoolDay: isSchoolDayToday
        )
    }

    // MARK: - Filtering & Sorting

    /// The roster narrowed and ordered for display. Pure: `students` is the
    /// workspace roster (`RosterStore.all`), filtered and sorted in memory.
    /// `former` lists the children who have left (withdrawn or transferred)
    /// instead of the class.
    static func filteredStudents(
        _ students: [CDStudent],
        filter: StudentsFilter,
        sortOrder: SortOrder,
        searchString: String = "",
        former: Bool = false,
        today: Date = Date()
    ) -> [CDStudent] {
        let query = searchString.trimmed().isEmpty ? nil : searchString.normalizedForComparison()
        let matching = students.filter { student in
            guard student.hasLeft() == former else { return false }
            if let level = filter.level, student.level != level { return false }
            if let query {
                // The names she's known by, nickname included, folded as the query is.
                let names = [student.firstName, student.lastName, student.fullName, student.nickname ?? ""]
                    .map { $0.normalizedForComparison() }
                if !names.contains(where: { !$0.isEmpty && $0.contains(query) }) { return false }
            }
            return true
        }
        return sorted(matching.uniqueByID, by: sortOrder, today: today)
    }

    private static func sorted(_ students: [CDStudent], by sortOrder: SortOrder, today: Date) -> [CDStudent] {
        switch sortOrder {
        case .manual:
            return students.sorted { lhs, rhs in
                lhs.manualOrder == rhs.manualOrder
                    ? byName(lhs, rhs)
                    : lhs.manualOrder < rhs.manualOrder
            }
        case .alphabetical:
            return students.sorted(by: byName)
        case .age:
            // Youngest first; children with no birthday on file last.
            return students.sorted { lhs, rhs in
                switch (lhs.birthday, rhs.birthday) {
                case let (l?, r?) where l != r: return l > r
                case (.some, nil): return true
                case (nil, .some): return false
                default: return lhs.manualOrder < rhs.manualOrder
                }
            }
        case .birthday:
            // Soonest first; children with no birthday on file last (bug hunt 2026-10-11, #31).
            let todayStart = AppCalendar.shared.startOfDay(for: today)
            return students.sorted { lhs, rhs in
                let l = lhs.birthday.map { nextBirthday(from: $0, relativeTo: todayStart) } ?? .distantFuture
                let r = rhs.birthday.map { nextBirthday(from: $0, relativeTo: todayStart) } ?? .distantFuture
                return l == r ? lhs.manualOrder < rhs.manualOrder : l < r
            }
        }
    }

    private static func byName(_ lhs: CDStudent, _ rhs: CDStudent) -> Bool {
        let order = lhs.fullName.localizedCaseInsensitiveCompare(rhs.fullName)
        return order == .orderedSame ? lhs.manualOrder < rhs.manualOrder : order == .orderedAscending
    }

    private static func nextBirthday(from birthday: Date, relativeTo today: Date) -> Date {
        AgeUtils.nextBirthday(for: birthday, today: today, calendar: AppCalendar.shared) ?? .distantFuture
    }

    // MARK: - Data Loading

    /// Rebuilds everything now (first appearance, tests).
    func loadDataOnDemand(
        viewContext: NSManagedObjectContext,
        calendar: Calendar,
        students: [CDStudent]
    ) {
        loadAttendance(viewContext: viewContext, calendar: calendar)
        buildTableCaches(viewContext: viewContext, calendar: calendar, students: students)
        countOpenWork(viewContext: viewContext, students: students)
    }

    /// Refreshes 300 ms after the last request, so a burst of saves reloads
    /// once. `students` is read when the wait ends, so the refresh sees the
    /// roster as it is then.
    func requestRefresh(
        viewContext: NSManagedObjectContext,
        calendar: Calendar,
        students: @escaping @MainActor () -> [CDStudent]
    ) {
        pendingRefresh?.cancel()
        pendingRefresh = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self else { return }
            self.refreshIfNeeded(viewContext: viewContext, calendar: calendar, students: students())
        }
    }

    /// Reloads only what moved since the last call: today's attendance when an
    /// attendance row changed or the day turned over; the lesson and
    /// observation caches when one of their inputs changed, or the day (or
    /// counter epoch) turned over; the open work when a work row changed. An
    /// attendance tap or a check-in rebuilds nothing else.
    func refreshIfNeeded(
        viewContext: NSManagedObjectContext,
        calendar: Calendar,
        students: [CDStudent]
    ) {
        let stamp = TableCacheStamp(calendar: calendar)
        let attendanceMoved = attendanceFlag(for: viewContext).consume(pendingIn: viewContext)
        if attendanceMoved || attendanceLoadedFor != stamp.day {
            loadAttendance(viewContext: viewContext, calendar: calendar)
        }
        let inputsMoved = tableCacheFlag(for: viewContext).consume(pendingIn: viewContext)
        if inputsMoved || tableCachesBuiltFor != stamp {
            buildTableCaches(viewContext: viewContext, calendar: calendar, students: students)
        }
        let workMoved = workFlag(for: viewContext).consume(pendingIn: viewContext)
        if workMoved || !workCounted {
            countOpenWork(viewContext: viewContext, students: students)
        }
    }

    private func loadAttendance(viewContext: NSManagedObjectContext, calendar: Calendar) {
        // Cleared before the load, so a change that lands during it counts.
        _ = attendanceFlag(for: viewContext).consume(pendingIn: viewContext)
        attendanceLoadCount += 1
        let today = calendar.startOfDay(for: Date())
        attendanceLoadedFor = today
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let request = CDFetchRequest(CDAttendanceRecord.self)
        request.predicate = NSPredicate(format: "date >= %@ AND date < %@", today as CVarArg, tomorrow as CVarArg)
        let (presence, taken) = Self.presence(from: viewContext.safeFetch(request))
        if presence != presenceByStudent { presenceByStudent = presence }
        if taken != attendanceTaken { attendanceTaken = taken }
        let schoolDay = SchoolDayChecker.isSchoolDay(today, using: viewContext)
        if schoolDay != isSchoolDayToday { isSchoolDayToday = schoolDay }
    }

    /// Today's mark per child. A child with two rows for the day (a CloudKit
    /// duplicate) takes the one the attendance grid and the Meetings queue
    /// show (`deduplicatedPerStudentDay`). Late carries the time she was
    /// marked in (`markedAt`), and left early the time she went (`leftAt`).
    static func presence(
        from records: [CDAttendanceRecord]
    ) -> (byStudent: [UUID: StudentSignals.Presence], taken: Bool) {
        var byStudent: [UUID: StudentSignals.Presence] = [:]
        var taken = false
        for record in records.deduplicatedPerStudentDay() {
            guard let id = UUID(uuidString: record.studentID) else { continue }
            let presence = presence(of: record)
            if presence != .unmarked { taken = true }
            if byStudent[id] == nil || byStudent[id] == .unmarked {
                byStudent[id] = presence
            }
        }
        return (byStudent, taken)
    }

    static func presence(of record: CDAttendanceRecord) -> StudentSignals.Presence {
        switch record.status {
        case .present: return .here
        case .tardy: return .late(arrived: record.markedAt)
        case .absent: return .absent
        case .leftEarly: return .leftEarly(at: record.leftAt)
        case .unmarked: return .unmarked
        }
    }

    private func buildTableCaches(viewContext: NSManagedObjectContext, calendar: Calendar, students: [CDStudent]) {
        // Cleared before the build, so a change that lands during it counts.
        _ = tableCacheFlag(for: viewContext).consume(pendingIn: viewContext)
        tableCachesBuiltFor = TableCacheStamp(calendar: calendar)
        tableCacheBuildCount += 1
        let ids = Set(students.compactMap(\.id))

        let lastLessons = Self.lastLessons(for: ids, using: viewContext, calendar: calendar)
        if lastLessons != cachedLastLessons { cachedLastLessons = lastLessons }

        let next = StudentUpNext.nextLessons(for: ids, in: viewContext, readsUpNext: readsUpNext)
        if next != cachedNextLessons { cachedNextLessons = next }

        let latest = Self.latestObservationDates(for: ids, in: viewContext)
        if latest != cachedLastObservationDates { cachedLastObservationDates = latest }

        let meetings = MeetingRhythm.statuses(for: students, in: viewContext)
        if meetings != cachedMeetingStatuses { cachedMeetingStatuses = meetings }
    }

    private func countOpenWork(viewContext: NSManagedObjectContext, students: [CDStudent]) {
        _ = workFlag(for: viewContext).consume(pendingIn: viewContext)
        workCounted = true
        workLoadCount += 1
        let counts = Self.openWorkCounts(for: Set(students.compactMap(\.id)), in: viewContext)
        if counts != cachedOpenWorkCounts { cachedOpenWorkCounts = counts }
    }
}
