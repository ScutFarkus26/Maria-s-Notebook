// TodayViewModel.swift
// View model powering the Today hub. Fetches lessons, work items, and plan items
// for the selected day. Uses lightweight lookup caches to avoid per-row fetches.
//
// Delegates to:
// - TodayDataFetcher: All database fetch operations
// - TodayScheduleBuilder: Schedule construction from work data
// - TodayAttendanceLoader: Attendance processing
// - TodayCacheManager: CDStudent/lesson/work caching
// - TodayTypes: Shared type definitions

import Foundation
import SwiftUI
import CoreData
import OSLog

/// View model for the Today screen.
/// - Manages date selection and a level filter.
/// - Builds in-memory caches to avoid repeated fetches per row.
@Observable
final class TodayViewModel {

    // MARK: - Type Aliases (for backwards compatibility)

    typealias AttendanceSummary = CosmicDaybook.AttendanceSummary
    typealias LevelFilter = CosmicDaybook.LevelFilter

    // MARK: - Dependencies

    let context: NSManagedObjectContext
    @ObservationIgnored private var calendar: Calendar
    private let cacheManager = TodayCacheManager()

    /// The ready queue, rebuilt only when one of its inputs changes — not on
    /// every attendance tap or todo toggle (see +ReadyForNext).
    let readyQueue: ReadyQueueLoader
    /// The Up next trial's section (rebuilt only when its inputs change).
    let upNext = UpNextTodayModel()
    /// Flips when one of `reloadInputEntities` changes; `reload()` clears it,
    /// so a change Today saved and reloaded for itself asks for nothing more.
    @ObservationIgnored let reloadInputs: ManagedObjectChangeFlag
    /// How many times `reload()` has run (for tests pinning the change gate).
    @ObservationIgnored private(set) var reloadCount = 0
    /// Whether `reload()` has run once: until then an empty list means "not
    /// read yet", not "nothing scheduled".
    private(set) var hasLoaded = false

    // MARK: - Inputs

    var date: Date {
        didSet {
            let normalized = date.startOfDay
            if date != normalized {
                date = normalized
                return
            }
            // Clear recent notes student cache when date changes to prevent unbounded growth
            recentNoteStudentsByID.removeAll(keepingCapacity: true)
            scheduleReload()
        }
    }
    var levelFilter: LevelFilter = .all { didSet { scheduleReload() } }

    // MARK: - Outputs
    // `private(set)` where only this file writes; `agendaItems` and `halves`
    // are written by extensions in other files.

    private(set) var todaysLessons: [CDLessonAssignment] = []

    // CDWorkModel-based lists
    private(set) var staleFollowUps: [FollowUpWorkItem] = []
    /// Every stale work item; `staleFollowUps` keeps only the top
    /// `TodayScheduleBuilder.staleRowLimit`.
    private(set) var staleTotalCount = 0
    /// Gone quiet's rows: `staleFollowUps`, a group or flexible lesson's
    /// children sharing one row, most quiet first.
    private(set) var goneQuietItems: [AgendaItem] = []
    /// Open todos linked to work with a row on Today (Gone quiet, and the
    /// due check-ins in the Todos list), folded onto those rows.
    private(set) var linkedTodos: TodayLinkedTodos = .empty

    // The day's lessons and booked meetings, Morning then Afternoon
    // (`setAgenda`), and by half.
    var agendaItems: [AgendaItem] = []
    var halves = TodayDayHalves.Split<AgendaItem>()
    /// Set by a drop in the Lessons list so the next `setAgenda` slides the
    /// rows into the order it rebuilds, rather than snapping them there.
    /// Used once; every other reload stays unanimated.
    @ObservationIgnored var animatesNextAgenda = false

    // Completed work, the day's calendar events, scheduled and completed meetings
    private(set) var completedWork: [CDWorkModel] = []
    private(set) var todaysCalendarEvents: [CDCalendarEvent] = []
    private(set) var scheduledMeetings: [CDScheduledMeeting] = []
    /// Every booking on the day, under any level filter: a meeting hidden by
    /// the filter still takes the guide's time (`TodayMeetingTimes`).
    private(set) var dayMeetings: [CDScheduledMeeting] = []
    /// Where the day's meetings go, and the lessons' times they go among.
    var meetingTimes = TodayMeetingTimes.empty
    private(set) var completedMeetings: [CDStudentMeeting] = []

    /// The day's blocks on the Schedules timetable, in time order (`TodayScheduleRows`).
    var scheduleRows: [TodayScheduleRows.Row] = []
    /// The teacher's time with the other class, when the Merged classes add-on is on.
    var mergedClassBlocks: [TodayMergedClassBlock] = []

    private(set) var attendanceSummary: AttendanceSummary = AttendanceSummary()
    private(set) var absentToday: [UUID] = []
    private(set) var leftEarlyToday: [UUID] = []
    /// Every child marked absent on the selected day, whatever the level
    /// filter (`absentToday` is filtered) — for the lesson rows.
    private(set) var absentStudentIDs: Set<UUID> = []
    /// Every child marked present or late on the selected day — who lesson
    /// rows count as here.
    private(set) var hereStudentIDs: Set<UUID> = []
    /// Whether any child has an attendance mark today; lesson rows say
    /// "6 of 7 here" only once it is.
    private(set) var attendanceTaken = false

    /// Lessons on the day that have a plan to open, decided once per reload.
    private(set) var lessonIDsWithPlan: Set<UUID> = []

    /// "Check first: …" for each child on a lesson not yet given, by
    /// presentation id then child, decided once per reload
    /// (`TodayViewModel+CheckFirst.swift`).
    private(set) var checkFirstLines: [UUID: [UUID: TodayCheckFirst]] = [:]

    /// A later school day's Up next lessons not on the calendar yet, by time
    /// (`TodayViewModel+DayAhead.swift`). Empty on today.
    var dayAheadPreview: [ReadyForTomorrow.Lesson] = []

    /// The practice buttons tapped on the lesson rows, so the row shows which
    /// one was chosen (`TodayViewModel+CheckFirst.swift`). Kept while the app
    /// is open; a closed piece of practice stays on its row for the day.
    var answeredPractice: [String: TodayAnsweredPractice] = [:]

    /// The end-of-day sweep's line (plan "Lessons essentials", step 4):
    /// unanswered plans from earlier days, and with today's, while Today shows
    /// the real today. Zero on any other day.
    private(set) var sweep = TodaySweepCount()

    /// Next up (step 5): every undated plan, longest wait first, while Today
    /// shows the real today; empty on any other day.
    private(set) var nextUpRows: [NextUpList.Row] = []

    // New Outputs for recent notes and their students
    private(set) var recentNotes: [CDNote] = []
    private(set) var recentNoteStudentsByID: [UUID: CDStudent] = [:]

    /// Due and overdue work check-ins, one per work, for the todo list.
    /// Departed children's rows are kept and marked (see TodayFollowUpLoader).
    private(set) var followUpCheckIns: [WorkCheckInFollowUp] = []
    /// Former students named on those rows — the enrolled cache never holds them.
    private(set) var departedStudentsByID: [UUID: CDStudent] = [:]
    /// Every child the day's meetings name who is still in the notebook,
    /// enrolled or not, for the meeting rows' names.
    private(set) var meetingStudentsByID: [UUID: CDStudent] = [:]

    // MARK: - Cache Accessors (delegate to cacheManager)

    /// Students lookup dictionary (read-only access to cache)
    var studentsByID: [UUID: CDStudent] { cacheManager.studentsByID }

    /// Lessons lookup dictionary (read-only access to cache)
    var lessonsByID: [UUID: CDLesson] { cacheManager.lessonsByID }

    /// Returns the display name for a student ID
    func displayName(for studentID: UUID) -> String { cacheManager.displayName(for: studentID) }

    /// Returns the lesson name for a lesson ID
    func lessonName(for lessonID: UUID) -> String { cacheManager.lessonName(for: lessonID) }

    // MARK: - Error Reporting

    /// Throttle: last time a fetch error toast was shown (30s cooldown)
    @ObservationIgnored private var lastErrorToastTime: Date?

    private func showFetchErrorToast(_ collector: FetchErrorCollector) {
        let now = Date()
        if let last = lastErrorToastTime, now.timeIntervalSince(last) < 30 { return }
        lastErrorToastTime = now
        ToastService.shared.showError(collector.summary, actionLabel: "Retry") { [weak self] in
            self?.scheduleReload()
        }
    }

    // MARK: - Scheduling

    // ENERGY OPTIMIZATION: Debounce reloads to prevent excessive database queries
    // during rapid changes (e.g., date picker scrolling, filter changes).
    // The debounce itself lives in TodayViewModel+Refresh.swift.
    @ObservationIgnored var reloadTask: Task<Void, Never>?
    /// A reload asked for outright is pending; a change-gated request that
    /// replaces it must still reload. Cleared by `reload()`.
    @ObservationIgnored var reloadIsRequired = false

    /// Schedules a debounced reload. Use this for data-driven changes that may happen rapidly.
    /// For user-initiated changes, call reload() directly for immediate feedback.
    func scheduleReload() {
        reloadIsRequired = true
        debounceReload()
    }

    // MARK: - Init

    /// How many view models this process has made (for tests pinning that a
    /// redraw of Today's parent makes none; see `TodayRootView`).
    private(set) static var madeCount = 0

    init(context: NSManagedObjectContext, date: Date = Date(), calendar: Calendar = AppCalendar.shared) {
        Self.madeCount += 1
        self.context = context
        self.calendar = calendar
        self.readyQueue = ReadyQueueLoader(context: context)
        // Saves only (see `inputChanges()`): the history processor's signal
        // for Today's own save would land after its reload and ask again.
        self.reloadInputs = ManagedObjectChangeFlag(
            entityNames: Self.reloadInputEntities, context: context, listensForImportSignal: false
        )
        // Set date without triggering didSet (which would call scheduleReload)
        // The initial reload is deferred to handleViewAppear() via .task to avoid
        // competing with SwiftUI's initial body evaluation for the store coordinator.
        self.date = date.startOfDay

        // Clean up old agenda order entries and empty day pads: once a day per
        // store, on a background context (`TodayRetentionCleanup` has the history).
        TodayRetentionCleanup.startIfDue(for: context)
    }

    func setCalendar(_ cal: Calendar) {
        self.calendar = cal
        let normalized = self.date.startOfDay
        if self.date != normalized {
            self.date = normalized
        } else {
            scheduleReload()
        }
    }

    // MARK: - Public API

    // swiftlint:disable:next function_body_length
    func reload() {
        let signpost = Self.signposter.beginInterval("Today reload", id: Self.signposter.makeSignpostID())
        defer { Self.signposter.endInterval("Today reload", signpost) }
        reloadCount += 1
        // Cleared first: a change that lands from here on asks again.
        reloadIsRequired = false
        _ = reloadInputs.consume(pendingIn: context)

        // First, so the ready queue's record read, off the main thread when
        // it can be, runs alongside the fetches below instead of after them.
        refreshReadyForNextIfNeeded()
        upNext.refreshIfNeeded(context: context, day: date)

        let (day, nextDay) = AppCalendar.dayRange(for: date)
        let errorCollector = FetchErrorCollector()

        // PERFORMANCE: Fetch all data first, then batch update the observed properties
        // This reduces view re-renders from 7+ to 1 by coalescing all changes

        // 1. Fetch lessons data
        let lessonsResult = TodayLessonsLoader.fetchLessonsWithIDs(
            day: day, nextDay: nextDay, context: context, errorCollector: errorCollector
        )
        if !lessonsResult.lessons.isEmpty {
            cacheManager.loadStudentsIfNeeded(ids: lessonsResult.neededStudentIDs, context: context)
            cacheManager.loadLessonsIfNeeded(ids: lessonsResult.neededLessonIDs, context: context)
        }
        let filteredLessons = lessonsResult.lessons.isEmpty ? [] :
            TodayLevelFilterService.filterLessons(
                lessonsResult.lessons, studentsByID: studentsByID, levelFilter: levelFilter
            )

        // 2. Fetch work data once; the schedule and the follow-ups both read it
        let workFetch = TodayDataFetcher.fetchWorkData(
            day: day, nextDay: nextDay, referenceDate: date, context: context,
            errorCollector: errorCollector
        )
        if let workFetch {
            cacheManager.loadStudentsIfNeeded(ids: workFetch.neededStudentIDs, context: context)
            cacheManager.loadLessonsIfNeeded(ids: workFetch.neededLessonIDs, context: context)
        }
        let workResult = TodayWorkLoader.loadWork(
            from: workFetch, referenceDate: date,
            studentsByID: studentsByID, levelFilter: levelFilter, context: context
        )
        cacheManager.updateWork(workResult.workByID)

        // 2b. Due check-ins for the todo list (same fetch, list rules)
        let departed = cacheManager.departedStudents(context: context)
        let followUps = TodayFollowUpLoader.build(
            fetch: workFetch, day: day, nextDay: nextDay,
            studentsByID: studentsByID, departedStudentsByID: departed, levelFilter: levelFilter,
            context: context
        )

        // 3. Fetch completed work
        let completedResult = TodayWorkLoader.fetchCompletedWork(
            day: day, nextDay: nextDay, context: context, errorCollector: errorCollector
        )
        cacheManager.loadStudentsIfNeeded(ids: completedResult.neededStudentIDs, context: context)
        let filteredCompletedWork = TodayLevelFilterService.filterWork(
            completedResult.completedWork, studentsByID: studentsByID, levelFilter: levelFilter
        )

        // 5. Fetch calendar events
        let calendarEvents = TodayDataFetcher.fetchCalendarEvents(
            day: day, nextDay: nextDay, context: context, errorCollector: errorCollector
        )

        // 6. Fetch scheduled meetings, and the day on the Schedules timetable
        let meetingsResult = TodayDataFetcher.fetchScheduledMeetings(day: day, nextDay: nextDay, context: context)
        let scheduleDay = TodayScheduleRows.day(day, in: context, calendar: calendar)
        cacheManager.loadStudentsIfNeeded(ids: meetingsResult.neededStudentIDs, context: context)

        // 6a. Fetch completed meetings
        let completedMeetingsResult = TodayDataFetcher.fetchCompletedMeetings(
            day: day, nextDay: nextDay, context: context
        )
        cacheManager.loadStudentsIfNeeded(ids: completedMeetingsResult.neededStudentIDs, context: context)
        let meetingStudentIDs = meetingsResult.neededStudentIDs.union(completedMeetingsResult.neededStudentIDs)
        let meetingDeparted = departed.filter { meetingStudentIDs.contains($0.key) }
        let meetingStudents = cacheManager.enrolledStudents(ids: meetingStudentIDs, context: context)
            .merging(meetingDeparted) { enrolled, _ in enrolled }

        // 7. Fetch attendance
        let attendanceResult = TodayDataFetcher.fetchAttendance(
            day: day, nextDay: nextDay, context: context, errorCollector: errorCollector
        )
        cacheManager.loadStudentsIfNeeded(ids: attendanceResult.neededStudentIDs, context: context)
        let processedAttendance = TodayAttendanceLoader.processAttendance(
            records: attendanceResult.records, studentsByID: studentsByID, levelFilter: levelFilter
        )

        // 7. Fetch recent notes; their children resolve against the roster snapshot
        let notesResult = TodayDataFetcher.fetchRecentNotes(context: context, errorCollector: errorCollector)
        let missingStudentIDs = notesResult.neededStudentIDs.subtracting(recentNoteStudentsByID.keys)
        let updatedRecentNoteStudents = recentNoteStudentsByID.merging(
            cacheManager.enrolledStudents(ids: missingStudentIDs, context: context)
        ) { _, new in new }

        // 7b. Open todos linked to work on screen, folded onto those rows
        let workIDsOnScreen = Set(workResult.staleFollowUps.compactMap(\.work.id))
            .union(followUps.compactMap(\.work.id))
        let linked = TodayLinkedTodosLoader.load(
            workIDsOnScreen: workIDsOnScreen, day: day, calendar: calendar, context: context
        )

        // BATCH UPDATE: Apply all observed changes together to minimize view re-renders
        todaysLessons = filteredLessons
        staleFollowUps = workResult.staleFollowUps
        staleTotalCount = workResult.staleTotalCount
        goneQuietItems = TodayAgendaBuilder.groupFollowUpWork(workResult.staleFollowUps)
        linkedTodos = linked
        completedWork = filteredCompletedWork
        todaysCalendarEvents = calendarEvents
        // In the order fetched; `setAgenda` places them among the lessons.
        scheduledMeetings = TodayMeetingRows.filter(
            meetingsResult.meetings, studentsByID: studentsByID, levelFilter: levelFilter
        )
        completedMeetings = TodayMeetingRows.filterCompleted(
            completedMeetingsResult.meetings, studentsByID: studentsByID, levelFilter: levelFilter
        )
        dayMeetings = meetingsResult.meetings
        meetingStudentsByID = meetingStudents
        applyMergedClasses(day: day, scheduleDay: scheduleDay, lessons: filteredLessons)
        attendanceSummary = processedAttendance.summary
        absentToday = processedAttendance.absentStudentIDs
        leftEarlyToday = processedAttendance.leftEarlyStudentIDs
        absentStudentIDs = TodayAttendanceLoader.absentStudentIDs(in: attendanceResult.records)
        hereStudentIDs = TodayAttendanceLoader.hereStudentIDs(in: attendanceResult.records)
        attendanceTaken = TodayAttendanceLoader.isTaken(in: attendanceResult.records)
        lessonIDsWithPlan = TodayLessonsLoader.lessonIDsWithPlan(for: filteredLessons, lessonsByID: lessonsByID)
        let checkFirst = Self.checkFirstLines(for: filteredLessons, lessons: lessonCatalog?.all, in: context)
        if checkFirst != checkFirstLines { checkFirstLines = checkFirst }
        let showsToday = AppCalendar.shared.isDateInToday(day)
        let sweepNow = showsToday ? TodaySweepCount.read(today: day, context: context) : TodaySweepCount()
        if sweepNow != sweep { sweep = sweepNow }
        let nextUp = showsToday ? NextUpList.rows(
            subject: { [upNext] in upNext.subject(lessonID: $0)?.title }, context: context
        ) : []
        if nextUp != nextUpRows { nextUpRows = nextUp }
        upNext.updateDayCheck(
            lessons: filteredLessons,
            lessonName: { [cacheManager] in cacheManager.lessonName(for: $0.resolvedLessonID) },
            name: { [cacheManager] id in UUID(uuidString: id).map { cacheManager.displayName(for: $0) } }
        )
        recentNotes = notesResult.notes
        recentNoteStudentsByID = updatedRecentNoteStudents
        followUpCheckIns = followUps
        departedStudentsByID = departed

        // 8. The lessons, by half (due check-ins and quiet work have sections of their own).
        setAgenda(lessons: filteredLessons, day: day)
        refreshDayAheadPreview(day: day)

        // 9. Surface any fetch errors via toast
        if errorCollector.hasErrors {
            showFetchErrorToast(errorCollector)
        }
        if !hasLoaded { hasLoaded = true }
    }
}
