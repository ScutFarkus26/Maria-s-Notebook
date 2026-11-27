// PresentationsViewModel.swift
// ViewModel to cache expensive blocking logic and optimize PresentationsView performance
// Preserves all existing functionality while improving responsiveness

import Foundation
import SwiftUI
import CoreData

@Observable
final class PresentationsViewModel {
    // MARK: - State
    var readyLessons: [CDLessonAssignment] = []
    var blockedLessons: [CDLessonAssignment] = []
    /// Per-assignment blocking results with per-student readiness.
    var blockingResults: [UUID: BlockingAlgorithmEngine.BlockingCheckResult] = [:]
    var daysSinceLastLessonByStudent: [UUID: Int] = [:]
    var lastAreaByStudent: [UUID: String] = [:]
    var openWorkCountByStudent: [UUID: Int] = [:]
    /// Ready lessons waiting more than 14 school days, and presentations a
    /// child missed by being absent in the last 14 days: worked out in
    /// `updateAsync`, never in the section's `body` (state layer review
    /// 2026-11-22, item 13).
    private(set) var overdueReadyLessons: [CDLessonAssignment] = []
    private(set) var recentlyMissedLessons: [CDLessonAssignment] = []

    // Expose cached students for use in filteredSnapshot (avoids redundant fetching)
    var cachedStudents: [CDStudent] {
        self.cachedStudentsStorage
    }

    // Expose cached lessons for inbox filtering (avoids redundant fetching)
    var lessons: [CDLesson] {
        self.cachedLessons
    }

    /// Lookup dictionary rebuilt during `updateAsync` so filter/sort paths don't re-allocate.
    var lessonsByIDCache: [UUID: CDLesson] = [:]

    /// Lookup dictionary rebuilt during `updateAsync` so filter/sort paths don't re-allocate.
    var studentsByIDCache: [UUID: CDStudent] = [:]

    // MARK: - Dependencies
    var viewContext: NSManagedObjectContext?
    var calendar: Calendar = .current

    // MARK: - Cache State
    @ObservationIgnored private var lastUpdateDate: Date?
    private var cachedLessons: [CDLesson] = []
    /// Every lesson assignment, cached during update — used by Suggest Next.
    var cachedLessonAssignments: [CDLessonAssignment] = []
    private var cachedStudentsStorage: [CDStudent] = []

    // PERFORMANCE: the pending update, kept so a newer one can cancel it
    @ObservationIgnored private(set) var pendingUpdateTask: Task<Void, Never>?
    /// How many times `update` refetched the assignment table (tests pin the gate).
    @ObservationIgnored private(set) var assignmentFetchCount = 0

    // PERFORMANCE: Use hash-based change detection
    @ObservationIgnored private var lastLessonAssignmentChangeHash: Int?
    @ObservationIgnored private var lastLessonsHash: Int?
    @ObservationIgnored private var lastWorkModelHash: Int?
    @ObservationIgnored private var lastStudentsHash: Int?
    /// Order and test students (`settingsHash`).
    @ObservationIgnored private var lastSettingsHash: Int?
    /// Sub-area default rules and the preceding lessons' mastery marks
    /// (`readinessInputsHash`).
    @ObservationIgnored private var lastReadinessInputsHash: Int?
    /// The day, the school calendar and the attendance Missed reads
    /// (`ReadySliceInputs.hash`).
    @ObservationIgnored private var lastReadySliceHash: Int?

    /// Bumped on every `LessonAssignment` change the view context could see;
    /// the cached table and its hash stand in for a refetch only while stored
    /// at the current generation (see `+AssignmentGate`).
    @ObservationIgnored var assignmentsGeneration = 0
    @ObservationIgnored var cachedAssignmentsGeneration: Int?
    @ObservationIgnored weak var observedContext: NSManagedObjectContext?
    // `nonisolated(unsafe)` for the nonisolated `deinit`; written on the main actor only.
    @ObservationIgnored nonisolated(unsafe) var assignmentObservers: [NSObjectProtocol] = []

    // MARK: - Initialization
    init() {}

    deinit {
        assignmentObservers.forEach(NotificationCenter.default.removeObserver)
    }

    // MARK: - Memory Pressure

    /// Releases every cached object graph this view model pins.
    ///
    /// The caches are lifetime-scoped — once `update` runs they hold lessons,
    /// students, and assignments for as long as the view model
    /// lives. Under memory pressure that's worth giving back; the change-detection
    /// hashes and `lastUpdateDate` are cleared alongside them so the next `update`
    /// sees "changed" and refetches instead of short-circuiting on stale state.
    func clearCaches() {
        cachedLessons = []
        cachedLessonAssignments = []
        cachedStudentsStorage = []
        lessonsByIDCache = [:]
        studentsByIDCache = [:]
        blockingResults = [:]
        daysSinceLastLessonByStudent = [:]
        lastAreaByStudent = [:]
        openWorkCountByStudent = [:]
        readyLessons = []
        blockedLessons = []
        overdueReadyLessons = []
        recentlyMissedLessons = []

        lastUpdateDate = nil
        cachedAssignmentsGeneration = nil
        lastLessonAssignmentChangeHash = nil
        lastLessonsHash = nil
        lastWorkModelHash = nil
        lastStudentsHash = nil
        lastSettingsHash = nil
        lastReadinessInputsHash = nil
        lastReadySliceHash = nil
    }

    // MARK: - Public API

    // Fetch data and update the view model.
    // PERFORMANCE: Runs in a task on the main actor that pauses between its
    // steps, so a newer update can cancel it and the screen stays responsive.
    // swiftlint:disable:next function_parameter_count
    func update(
        viewContext: NSManagedObjectContext,
        calendar: Calendar,
        inboxOrderRaw: String,
        showTestStudents: Bool,
        testStudentNamesRaw: String,
        lessons: [CDLesson],
        students: [CDStudent]
    ) {
        // Cancel any pending update task
        pendingUpdateTask?.cancel()

        // Launch the update in its own main-actor task
        pendingUpdateTask = Task { @MainActor in
            await updateAsync(
                viewContext: viewContext,
                calendar: calendar,
                inboxOrderRaw: inboxOrderRaw,
                showTestStudents: showTestStudents,
                testStudentNamesRaw: testStudentNamesRaw,
                lessons: lessons,
                students: students
            )
        }
    }

    // Internal async implementation of update logic
    // swiftlint:disable:next function_parameter_count function_body_length
    private func updateAsync(
        viewContext: NSManagedObjectContext,
        calendar: Calendar,
        inboxOrderRaw: String,
        showTestStudents: Bool,
        testStudentNamesRaw: String,
        lessons: [CDLesson],
        students: [CDStudent]
    ) async {
        self.viewContext = viewContext
        self.calendar = calendar
        observeAssignmentChanges(in: viewContext)

        // Unchanged assignments are the same live objects a refetch would
        // return, with the same hash; only refetch when one moved.
        let generation = assignmentsGeneration
        let (lessonAssignments, laHash): ([CDLessonAssignment], Int)
        if cachedAssignmentsGeneration == generation, let lastHash = lastLessonAssignmentChangeHash {
            (lessonAssignments, laHash) = (cachedLessonAssignments, lastHash)
        } else {
            lessonAssignments = fetchLessonAssignmentsData(from: viewContext)
            assignmentFetchCount += 1
            laHash = computeLessonAssignmentHash(lessonAssignments)
            await Task.yield()
            if Task.isCancelled { return }
        }

        let workRequest = CDFetchRequest(CDWorkModel.self)
        workRequest.predicate = WorkStatus.openPredicate
        workRequest.relationshipKeyPathsForPrefetching = ["participants"]
        let workModels = viewContext.safeFetch(workRequest)
        // What the blocking check reads off the lesson before each Inbox row; gathered
        // by the place the Class Grid's Brewing mark asks too (`InboxPlacement`).
        let inboxRows = InboxPlacement.inboxRows(among: lessonAssignments)
        let preceding = InboxPlacement.PrecedingRecord(
            inboxRows: inboxRows, lessons: lessons, allLessonAssignments: lessonAssignments, in: viewContext
        )
        // Prerequisites from other sequences to check first (A6): never a lock.
        let checkFirst = InboxPlacement.checkFirst(inboxRows: inboxRows, lessons: lessons, in: viewContext)
        await Task.yield()
        if Task.isCancelled { return }

        let lHash = Self.lessonsHash(lessons)
        let sHash = computeStudentsHash(students)
        let wHash = computeWorkModelHash(workModels + preceding.closedWork)
        let settingsHash = Self.settingsHash(inboxOrderRaw, showTestStudents, testStudentNamesRaw)
        let readinessHash = InboxPlacement.readinessHash(
            Self.readinessInputsHash(
                sequenceSettings: viewContext.safeFetch(CDFetchRequest(CDLessonSequenceSettings.self)),
                masteryMarks: preceding.masteryMarks
            ),
            checkFirst: checkFirst
        )
        // Overdue and Missed also move with the day, the school calendar and
        // attendance, none of which the readiness engine reads.
        let now = Date()
        let sliceInputs = readySliceInputs(among: lessonAssignments, asOf: now, in: viewContext)
        let coreChanged = laHash != lastLessonAssignmentChangeHash
            || lHash != lastLessonsHash
            || sHash != lastStudentsHash
            || wHash != lastWorkModelHash
            || settingsHash != lastSettingsHash
            || readinessHash != lastReadinessInputsHash
        if !coreChanged && lastUpdateDate != nil {
            // Same hash as the cached array: it still stands for the store.
            cachedAssignmentsGeneration = generation
            // Only the two slices can have moved; the lists didn't.
            if sliceInputs.hash != lastReadySliceHash {
                overdueReadyLessons = overdueReady(among: readyLessons, asOf: now, in: viewContext)
                recentlyMissedLessons = sliceInputs.recentlyMissed
                lastReadySliceHash = sliceInputs.hash
            }
            return
        }

        #if DEBUG
        PerformanceLogger.logScreenLoad(
            screenName: "PresentationsViewModel",
            itemCounts: [
                "lessonAssignments": lessonAssignments.count,
                "lessons": lessons.count,
                "students": students.count,
                "workModels": workModels.count
            ]
        )
        #endif

        cachedLessons = lessons

        let visibleStudents = TestStudentsFilter.filterVisible(
            students.filterEnrolled(), show: showTestStudents, namesRaw: testStudentNamesRaw
        )
        cachedStudentsStorage = visibleStudents

        // Rebuild lookup caches once per update so filter/sort paths are O(1) per access.
        lessonsByIDCache = Dictionary(
            lessons.compactMap { guard let id = $0.id else { return nil }; return (id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        studentsByIDCache = Dictionary(
            visibleStudents.compactMap { guard let id = $0.id else { return nil }; return (id, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        // Count open work items per student for suggest-next scoring
        var workCounts: [UUID: Int] = [:]
        for work in workModels {
            guard let sid = UUID(uuidString: work.studentID) else { continue }
            workCounts[sid, default: 0] += 1
        }
        self.openWorkCountByStudent = workCounts

        calculateDaysSinceLastLesson(
            lessonAssignments: lessonAssignments, lessons: lessons, students: visibleStudents
        )
        await Task.yield()
        if Task.isCancelled { return }

        let judged = Set(visibleStudents.compactMap(\.id))
        let partition = partitionIntoReadyAndBlocked(
            inboxRows: inboxRows,
            blockingResults: InboxPlacement.addingCheckFirst(
                checkFirst,
                to: InboxPlacement.results(
                    inboxRows: inboxRows,
                    lessons: lessons,
                    allLessonAssignments: lessonAssignments,
                    openWork: workModels,
                    preceding: preceding,
                    judgedStudentIDs: judged
                ),
                judgedStudentIDs: judged
            ),
            inboxOrderRaw: inboxOrderRaw
        )
        let overdue = overdueReady(among: partition.ready, asOf: now, in: viewContext)
        self.readyLessons = partition.ready
        self.blockedLessons = partition.blocked
        self.blockingResults = partition.blockingResultsMap
        self.overdueReadyLessons = overdue
        self.recentlyMissedLessons = sliceInputs.recentlyMissed

        // "What I last saw", recorded only now that the lists show it, with no
        // pause in between. An update cancelled at a pause above leaves all of
        // it untouched, so the update that cancelled it finds the change still
        // to do. Written before the last pause, these made that next update
        // take the cached table with the new hash, see nothing changed and
        // return, and the lists kept their old rows (state layer review
        // 2026-11-22, B2).
        cachedLessonAssignments = lessonAssignments
        cachedAssignmentsGeneration = generation
        lastLessonAssignmentChangeHash = laHash
        lastLessonsHash = lHash
        lastWorkModelHash = wHash
        lastStudentsHash = sHash
        lastSettingsHash = settingsHash
        lastReadinessInputsHash = readinessHash
        lastReadySliceHash = sliceInputs.hash
        lastUpdateDate = Date()
    }

    private func fetchLessonAssignmentsData(from viewContext: NSManagedObjectContext) -> [CDLessonAssignment] {
        #if DEBUG
        return PerformanceLogger.measure(
            screenName: "PresentationsViewModel - Fetch LessonAssignments",
            operation: { viewContext.safeFetch(CDFetchRequest(CDLessonAssignment.self)) }
        )
        #else
        return viewContext.safeFetch(CDFetchRequest(CDLessonAssignment.self))
        #endif
    }

    private func partitionIntoReadyAndBlocked(
        inboxRows allUnscheduled: [CDLessonAssignment],
        blockingResults: InboxPlacement.Results,
        inboxOrderRaw: String
    ) -> PresentationPartition {
        var ready: [CDLessonAssignment] = []
        var blocked: [CDLessonAssignment] = []
        for la in allUnscheduled {
            let result = la.id.flatMap { blockingResults[$0] }
                ?? BlockingAlgorithmEngine.BlockingCheckResult(
                    isBlocked: false, prereqOpenCount: 0, perStudentReadiness: [:]
                )
            if result.isBlocked { blocked.append(la) } else { ready.append(la) }
        }
        let ordered = InboxOrderStore.orderedUnscheduled(from: ready, orderRaw: inboxOrderRaw)
        blocked.sort { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }
        return PresentationPartition(ready: ordered, blocked: blocked,
                                     blockingResultsMap: blockingResults)
    }
}

// MARK: - Cache Query Helpers

extension PresentationsViewModel {
    /// The unscheduled inbox split in two, plus the blocking check each row was
    /// judged by — the three values `refresh` assigns straight onto the model.
    struct PresentationPartition {
        let ready: [CDLessonAssignment]
        let blocked: [CDLessonAssignment]
        let blockingResultsMap: [UUID: BlockingAlgorithmEngine.BlockingCheckResult]
    }

    /// The children holding up a brewing lesson, for the marker on their
    /// chips: the ones the readiness engine found not ready. A separate lookup
    /// used to find the earlier lesson's presentation only when it had exactly
    /// the same children, so a group drawn from two earlier groups showed no
    /// marker (bug hunt 2026-11-03 #9).
    func blockingStudentIDs(of la: CDLessonAssignment) -> Set<UUID> {
        guard let id = la.id, let result = blockingResults[id] else { return [] }
        return Set(result.perStudentReadiness.values.filter { !$0.isReady }.map(\.studentID))
    }

}
