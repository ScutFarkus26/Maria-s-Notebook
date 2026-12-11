// StudentLearningLoader.swift
// Loads the Learning tab for one child: a handful of fetches scoped to her
// (`CurriculumMapLoader.snapshot(forStudent:in:)`) plus her open follow-ups,
// her cells from the Class Grid's engine, then the summary. Nothing is read
// while the tab draws.

import CoreData
import Foundation

enum StudentLearningLoader {

    /// Her records, read in one pass; Sendable, so a background context can
    /// read them.
    struct Records: Sendable {
        let input: CurriculumMapInput
        let cells: [UUID: CurriculumCell]
        /// Her open follow-ups' raw actions, by lesson.
        let followUps: [UUID: String]
    }

    /// Call on the context's queue (inside `perform`, or on the view context).
    nonisolated static func records(for studentID: UUID, in context: NSManagedObjectContext) -> Records {
        let input = CurriculumMapLoader.snapshot(forStudent: studentID, in: context)
        let request = CDFetchRequest(CDLessonPresentation.self)
        request.predicate = NSPredicate(
            format: "studentID ==[c] %@ AND followUpActionRaw != nil AND followUpResolvedAt == nil",
            studentID.uuidString
        )
        var followUps: [UUID: String] = [:]
        for row in context.safeFetch(request) {
            guard let lessonID = UUID(uuidString: row.lessonID), let raw = row.followUpActionRaw else { continue }
            followUps[lessonID] = raw
        }
        return Records(
            input: input,
            cells: ClassGridEngine.cells(for: studentID, input: input),
            followUps: followUps
        )
    }

    /// The summary from her records. `startMonth`/`startDay` are the
    /// school-year start (`SchoolYearStore`).
    static func summary( // swiftlint:disable:this function_parameter_count
        records: Records,
        upNextLessonID: UUID?,
        startMonth: Int,
        startDay: Int,
        today: Date,
        calendar: Calendar,
        schoolDaysSince: (Date) -> Int
    ) -> StudentLearningSummary {
        let year = SchoolYear.containing(today, startMonth: startMonth, startDay: startDay, calendar: calendar)
        let first = SchoolYear.beginning(
            in: year.beginYear - (CurriculumTimeline.cycleYears - 1),
            startMonth: startMonth, startDay: startDay, calendar: calendar
        )
        // An unknown action reads Keep Watching, as `followUpAction` reads it.
        let followUps = records.followUps.mapValues { PresentationFollowUpAction(rawValue: $0) ?? .watchWork }
        let input = StudentLearningBuilder.Input(
            lessons: records.input.lessons,
            cells: records.cells,
            presentations: records.input.presentations,
            upNextLessonID: upNextLessonID,
            followUps: followUps,
            thisYear: year.range,
            cycle: DateRange(start: first.start, end: year.end),
            strandPlaces: records.input.strandPlaces
        )
        return StudentLearningBuilder.summary(input, schoolDaysSince: schoolDaysSince)
    }

    /// Everything on `context`, at once: for a picture or a test.
    static func load(
        studentID: UUID,
        upNextLessonID: UUID?,
        in context: NSManagedObjectContext,
        startMonth: Int,
        startDay: Int,
        today: Date = Date(),
        calendar: Calendar = AppCalendar.shared
    ) -> StudentLearningSummary {
        summary(
            records: records(for: studentID, in: context),
            upNextLessonID: upNextLessonID,
            startMonth: startMonth, startDay: startDay, today: today, calendar: calendar,
            schoolDaysSince: { SchoolCalendarService.shared.schoolDaysBetween(start: $0, end: today, using: context) }
        )
    }
}

/// The tab's loaded state. Her records are read on a background context;
/// the school days are counted on the view context's calendar cache.
///
/// The page owns it (`StudentDetailViewModel.learning`), not the tab, so
/// switching to Learning and back shows what was read rather than reading it
/// all again. The page marks it stale when something it reads changes while
/// the tab is away (`markStale`); the tab then reloads on its next visit.
@Observable
final class StudentLearningModel {
    private(set) var summary: StudentLearningSummary?

    /// What a load depends on besides the store.
    struct LoadKey: Hashable {
        let studentID: UUID?
        let upNextLessonID: UUID?
        let startMonth: Int
        let startDay: Int
    }

    @ObservationIgnored private var generation = 0
    /// The key of the last load started, and whether the store has moved
    /// since.
    @ObservationIgnored private var loadedKey: LoadKey?
    @ObservationIgnored private var isStale = false

    /// Something the tab reads changed: the next visit (or `reloadIfNeeded`)
    /// reads again.
    func markStale() {
        isStale = true
    }

    /// Whether a load for `key` would read anything new: never loaded, the
    /// key moved, or the store changed since.
    func needsLoad(for key: LoadKey) -> Bool {
        isStale || loadedKey != key || summary == nil
    }

    /// Loads for `key` when `needsLoad(for:)`, else does nothing.
    func loadIfNeeded(_ key: LoadKey, from viewContext: NSManagedObjectContext) async {
        guard needsLoad(for: key), let studentID = key.studentID else { return }
        loadedKey = key
        isStale = false
        await load(
            studentID: studentID, upNextLessonID: key.upNextLessonID, from: viewContext,
            startMonth: key.startMonth, startDay: key.startDay
        )
    }

    /// Loads (or reloads) her summary. A call that lands while another is in
    /// flight supersedes it.
    func load(
        studentID: UUID,
        upNextLessonID: UUID?,
        from viewContext: NSManagedObjectContext,
        startMonth: Int,
        startDay: Int
    ) async {
        guard let coordinator = viewContext.persistentStoreCoordinator else { return }
        generation += 1
        let mine = generation
        let background = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        background.persistentStoreCoordinator = coordinator
        background.undoManager = nil
        let records = await background.perform {
            StudentLearningLoader.records(for: studentID, in: background)
        }
        guard mine == generation else { return }
        let today = Date()
        summary = StudentLearningLoader.summary(
            records: records,
            upNextLessonID: upNextLessonID,
            startMonth: startMonth, startDay: startDay, today: today, calendar: AppCalendar.shared,
            schoolDaysSince: {
                SchoolCalendarService.shared.schoolDaysBetween(start: $0, end: today, using: viewContext)
            }
        )
    }
}
