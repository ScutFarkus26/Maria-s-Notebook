// ClassSubjectChecklistViewModel.swift
// Cosmic Daybook
//
// Extracted from ClassGridChecklistView.swift for better separation of concerns.
//
// The type is ClassAreaChecklistViewModel; its files kept the older "Subject" name.
//
// Extensions:
// - ClassSubjectChecklistViewModel+CellActions.swift         (toggle/mark/clear individual cells)
// - ClassSubjectChecklistViewModel+PresentationHelpers.swift (upsert history; Mastered/Clear: ChecklistCellRecords)
// - ClassSubjectChecklistViewModel+Collapsing.swift          (sequence bands folded away, per area)
// - ClassSubjectChecklistViewModel+Selection.swift           (clicks, cursor, card, selecting without a mode)
// - ClassSubjectChecklistViewModel+LadderSteps.swift         (the card's steps: presented, practicing, reviewing)
// - ClassSubjectChecklistViewModel+Presenting.swift          (drafts for the present-a-lesson sheet)
// - ClassSubjectChecklistViewModel+ReadyLens.swift           (Ready to Present: counts and the row's Plan)
// - ClassSubjectChecklistViewModel+Batch.swift               (the selection bar's marks)
// - ClassSubjectChecklistViewModel+Clearing.swift            (Clear, asking first when it takes history)
// - ClassSubjectChecklistViewModel+Removing.swift            (Unmark Presented and Remove Plan, asking first)
// - ClassSubjectChecklistViewModel+Saving.swift              (saves through SaveCoordinator; a failure is taken back)
// - ClassSubjectChecklistViewModel+Filtering.swift           (the lesson and student filters; applyFilters)
// - ClassSubjectChecklistViewModel+DeepLinks.swift           (a link to an area, a sequence or one lesson's row)
// - ClassSubjectChecklistViewModel+SubAreaOrder.swift        (Move Up / Move Down on a sub-area band)

import SwiftUI
import CoreData
import OSLog

// MARK: - ViewModel
// Manages data loading, area selection, and matrix state.
// Delegates to:
// - ClassGridEngine: Matrix state computation
// - ChecklistBatchActionExecutor: Batch operations
@Observable
final class ClassAreaChecklistViewModel {
    static let logger = Logger.lessons

    // `students`, `columns`, `visibleLessons` and `visibleSequences` are written by
    // +Filtering.applyFilters(), which lives in another file — hence internal rather than
    // private(set). Views read them only.

    /// The columns actually drawn: `rosterStudents` narrowed by `studentFilterIDs`.
    var students: [CDStudent] = []
    /// `students` in level blocks, for the Mac and iPad columns (the iPhone keeps roster order).
    var columns = ChecklistStudentColumns()
    @ObservationIgnored private var allStudents: [CDStudent] = []
    /// Every student the guide can filter to — the enrolled roster minus hidden test students.
    /// Column labels and the matrix key off this rather than `students`, so neither churns
    /// as the filter opens and closes.
    private(set) var rosterStudents: [CDStudent] = []
    /// Every lesson in the selected area.
    private(set) var lessons: [CDLesson] = []
    /// The rows actually drawn: `lessons` narrowed by `appliedLessonQuery`.
    var visibleLessons: [CDLesson] = []
    /// Every sequence in the selected area.
    var orderedSequences: [String] = []
    /// Sequences that still hold at least one visible lesson.
    var visibleSequences: [String] = []
    private(set) var availableAreas: [String] = []
    var selectedArea: String = ""

    // MARK: - Filter State
    // Both filters are display-only: they hide rows and columns and never touch records.
    // The matrix stays built over the whole area, so toggling a filter costs no fetches.

    /// Live text from the filter field. `appliedLessonQuery` trails it by the field's debounce.
    var lessonQuery: String = ""
    /// The debounced query the visible rows were computed from.
    var appliedLessonQuery: String = ""
    var lessonQueryTokens: [String] = []
    /// Empty means every student is shown.
    var studentFilterIDs: Set<UUID> = []
    /// Areas other than the selected one that hold matches for the current query.
    /// Populated only while the selected area has none, to keep the grid from dead-ending.
    var otherAreaMatches: [ChecklistAreaMatchCount] = []

    private(set) var matrixStates: [UUID: [UUID: StudentChecklistRowState]] = [:]
    /// The status bar's legend counts over the visible rows × visible students. Recomputed by
    /// `recomputeStatusCounts()` whenever the matrix or a filter changes.
    private(set) var statusCounts = ChecklistStatusCounts()
    /// The Class column's tallies per visible lesson, over the visible students. Recomputed
    /// alongside `statusCounts`.
    private(set) var rowSummaries: [UUID: ChecklistRowSummary] = [:]
    /// The selected area's folded-away sequence bands, in `ChecklistCollapsedSequences.key`
    /// form. Loaded with the area, saved by +Collapsing.
    var collapsedSequences: Set<String> = []
    /// All Marks, or Ready to Present (+ReadyLens). Not remembered: the grid opens on All Marks.
    var lens: ChecklistLens = .allMarks
    /// Where the collapsed bands are remembered; tests hand in their own suite.
    @ObservationIgnored var collapsedSequencesDefaults: UserDefaults = .standard
    /// Each lesson's predecessor's name, for the cell's "Not yet: … not presented" text.
    private(set) var precedingLessonNames: [UUID: String] = [:]
    /// Each lesson's predecessor, for the card's Previous lesson box.
    @ObservationIgnored private(set) var precedingLessonIDs: [UUID: UUID] = [:]

    // MARK: - Row Focus
    /// The lesson whose row a deep link asked to reveal. The grid scrolls to it
    /// and flashes it, then clears this back to nil so the flash doesn't linger.
    var focusedLessonID: UUID?
    /// The sequence band a deep link asked to open on ("View Class Progress"
    /// on a track card), as `visibleSequences` spells it. The view scrolls to
    /// it, as Jump to Sequence does, and clears this.
    var pendingSequenceJump: String?

    // MARK: - Multi-Selection State
    var selectedCells: Set<CellIdentifier> = []
    /// A Clear waiting for the guide's yes (+Clearing).
    var pendingClear: ChecklistClearRequest?
    /// An Unmark Presented or Remove Plan waiting for the guide's yes (+Removing).
    var pendingRemoval: ChecklistRemovalRequest?
    /// Where the Checklist's saves go, for the "Couldn't Save" alert (+Saving). The view
    /// hands in the app's; tests read their own.
    @ObservationIgnored var saveCoordinator = SaveCoordinator()
    /// The iPhone's Select mode (long-press → Select). The Mac and iPad have no mode:
    /// ⌘-click, Shift-click and a drag select there (+Selection).
    var isEditModeActive: Bool = false
    var isSelectionMode: Bool { isEditModeActive || !selectedCells.isEmpty }
    /// Where Shift-click and a drag reach from: the last cell clicked or ⌘-clicked.
    @ObservationIgnored var selectionAnchor: CellIdentifier?

    // MARK: - Cursor and Card
    /// The keyboard cursor: the cell the arrows move from and the keys act on. A click
    /// puts it on the clicked cell.
    var cursorCell: CellIdentifier?
    /// The cell whose card is open, nil when none is.
    var cardCell: CellIdentifier?
    /// The open card's dates, read when it opens and after each change made from it.
    var cardRecord = ChecklistCardRecord()
    /// The open card's previous lesson, as the guide wants to see it before giving this
    /// one; nil when the lesson starts its sequence or she hasn't had the one before.
    var cardPrevious: ChecklistCardPrevious?
    private let lessonsLogic = LessonsViewModel()
    /// The test-student setting last applied, so a refresh can apply it to the roster
    /// it fetches again.
    @ObservationIgnored private var showsTestStudents = true
    @ObservationIgnored private var testStudentNames = ""

    // OPTIMIZATION: Cache lessons-per-sequence to avoid filtering + sorting on every body evaluation.
    // The grid fills it while it draws (`lessonsSequenced`), so it is kept out of observation:
    // as a tracked property each fill invalidated the bands already drawn. What a band observes
    // is `lessonsCacheGeneration`, which every lookup reads and every reset bumps, so a filter
    // or a remote change still redraws a band that only ever read the cache.
    @ObservationIgnored private var cachedLessonsBySequence: [String: LessonsBySection] = [:]
    private var lessonsCacheGeneration = 0

    /// Lessons inside a single sequence, in their section bands, top to bottom.
    /// Each band's lessons are in curriculum order, and a band with an empty name is a
    /// run of lessons with no section (there can be several). `hasSections` is `false`
    /// when no band has a name — callers can skip rendering sub-header rows.
    /// See `LessonSectionGrouping`, which decides the bands.
    struct LessonsBySection {
        let bands: [LessonSectionGrouping.Band]
        let hasSections: Bool

        /// Lessons across every section.
        var lessonCount: Int { bands.reduce(0) { $0 + $1.lessons.count } }
        /// Every lesson, top to bottom.
        var lessons: [CDLesson] { bands.flatMap(\.lessons) }
    }

    func loadData(context: NSManagedObjectContext) {
        let fetched = enrolledStudents(context: context)
        self.allStudents = fetched
        self.rosterStudents = fetched
        self.students = fetched

        let allLessonsFetch = CDFetchRequest(CDLesson.self)
        let allLessons = context.safeFetch(allLessonsFetch)
        self.availableAreas = lessonsLogic.areas(from: allLessons)

        // Consume a deep link from AppRouter if present (+DeepLinks).
        let requestedSequence = consumeDeepLink(from: AppRouter.shared)
        if selectedArea.isEmpty, let first = availableAreas.first {
            selectedArea = first
        }
        // Refresh lessons and groups but skip matrix recompute —
        // the caller (onAppear) will call applyVisibilityFilter which recomputes.
        refreshLessonsAndSequences(context: context)
        if let requestedSequence { requestSequenceJump(requestedSequence) }
    }

    func applyVisibilityFilter(context: NSManagedObjectContext, show: Bool, namesRaw: String) {
        showsTestStudents = show
        testStudentNames = namesRaw
        self.rosterStudents = TestStudentsFilter.filterVisible(allStudents, show: show, namesRaw: namesRaw)
        applyFilters()
        recomputeMatrix(context: context)
    }

    private func enrolledStudents(context: NSManagedObjectContext) -> [CDStudent] {
        let studentFetch = CDFetchRequest(CDStudent.self)
        studentFetch.predicate = CDStudent.enrolledPredicate
        return context.safeFetch(studentFetch).sorted(by: Self.rosterOrder)
    }

    /// The roster fetched again, with the test-student setting last applied: a child who
    /// joined gets a column and one who left loses hers. It used to be fetched only on
    /// first appearance, though a synced roster change refreshes the grid (bug hunt
    /// 2026-11-03 #14). The filters that follow (`applyFilters`) narrow the columns.
    private func refreshRoster(context: NSManagedObjectContext) {
        let fetched = enrolledStudents(context: context)
        allStudents = fetched
        let visible = TestStudentsFilter.filterVisible(fetched, show: showsTestStudents, namesRaw: testStudentNames)
        if visible.map(\.objectID) != rosterStudents.map(\.objectID) { rosterStudents = visible }
    }

    /// Refresh lesson list and sequence ordering without recomputing the matrix.
    /// PERF: Uses area predicate to narrow the query instead of loading all lessons.
    private func refreshLessonsAndSequences(context: NSManagedObjectContext) {
        guard !selectedArea.isEmpty else { return }
        let sub = selectedArea.trimmed()
        // Use case-insensitive CONTAINS for area matching
        let lessonsDescriptor = CDFetchRequest(CDLesson.self)
        lessonsDescriptor.predicate = NSPredicate(format: "area CONTAINS[cd] %@", sub)
        let fetchedLessons = context.safeFetch(lessonsDescriptor)
        // Post-filter for exact match (localizedStandardContains is substring-based).
        // Trim the lesson's own area too, the way every other Lessons screen does —
        // a stray "Math " otherwise passed the CONTAINS predicate and then failed
        // here, so those lessons were missing from the grid and nowhere else.
        // A note for the guide (`isTeacherNote`) is no row: no child is given it.
        self.lessons = fetchedLessons.filter {
            $0.isGivable && $0.area.trimmed().caseInsensitiveCompare(sub) == .orderedSame
        }
        // `groups(for:)` only names the sequences a lesson was actually filed under, so
        // without the "" band the lessons still waiting for one had no band to render
        // in and dropped out of the grid entirely. It sits where the guide put it
        // (the map's "Ungrouped"), last until she moves it.
        self.orderedSequences = sequenceOrder(area: sub)
        let preceding = BlockingAlgorithmEngine.buildPrecedingLessonCache(self.lessons)
        self.precedingLessonNames = preceding.mapValues(\.name)
        self.precedingLessonIDs = preceding.compactMapValues(\.id)
        self.collapsedSequences = ChecklistCollapsedSequences.load(area: sub, defaults: collapsedSequencesDefaults)
        applyFilters()
    }

    /// The area's sub-areas in the guide's order, "" for the unfiled lessons' band.
    private func sequenceOrder(area: String) -> [String] {
        SubAreaOrder.withUngrouped(
            lessonsLogic.groups(for: area, lessons: lessons),
            hasUngrouped: lessons.contains { $0.sequence.trimmed().isEmpty },
            area: area, in: lessons.first?.managedObjectContext
        )
    }

    /// Reads the sub-area order again after another device changed it. The lessons and
    /// cells are unchanged, so nothing is fetched.
    func reloadSequenceOrder() {
        let area = selectedArea.trimmed()
        guard !area.isEmpty else { return }
        let order = sequenceOrder(area: area)
        guard order != orderedSequences else { return }
        orderedSequences = order
        applyFilters()
    }

    func refreshMatrix(context: NSManagedObjectContext) {
        refreshRoster(context: context)
        refreshLessonsAndSequences(context: context)
        refreshOtherAreaMatches(context: context)
        recomputeMatrix(context: context)
    }

    func lessonsSequenced(sequence: String) -> LessonsBySection {
        // Read before the cache, so a hit is observed too.
        _ = lessonsCacheGeneration
        if let cached = cachedLessonsBySequence[sequence] {
            return cached
        }
        let groupTrimmed = sequence.trimmed()
        let groupLessons = visibleLessons.filter {
            $0.sequence.trimmed().localizedCaseInsensitiveCompare(groupTrimmed) == .orderedSame
        }
        // Shared with the scope-and-sequence map so a guide reading one against the
        // other sees the same bands in the same order.
        let bands = LessonSectionGrouping.bands(for: groupLessons)
        let result = LessonsBySection(bands: bands, hasSections: bands.contains { !$0.name.isEmpty })
        cachedLessonsBySequence[sequence] = result
        return result
    }

    func invalidateLessonsCache() {
        cachedLessonsBySequence.removeAll()
        lessonsCacheGeneration &+= 1
    }

    /// Reveals one lesson's row: switches the grid to that lesson's own area and
    /// drops the text filter, which would otherwise be free to hide the very row
    /// being revealed. Switching the area re-runs the fetch through the view's
    /// `onChange(of: selectedArea)`, so nothing is refreshed twice here.
    func focusLesson(_ lessonID: UUID, area: String, context: NSManagedObjectContext) {
        let area = area.trimmed()
        if !area.isEmpty,
           area.localizedCaseInsensitiveCompare(selectedArea.trimmed()) != .orderedSame {
            selectedArea = area
        }
        clearLessonQuery(context: context)
        focusedLessonID = lessonID
    }

    func state(for student: CDStudent, lesson: CDLesson) -> StudentChecklistRowState? {
        guard let sid = student.id, let lid = lesson.id else { return nil }
        return matrixStates[sid]?[lid]
    }

    // MARK: - Multi-Selection Methods

    /// Returns the shared lesson ID if all selected cells are for the same lesson, otherwise nil.
    var selectedCellsSameLessonID: UUID? {
        guard !selectedCells.isEmpty else { return nil }
        let lessonIDs = Set(selectedCells.map(\.lessonID))
        return lessonIDs.count == 1 ? lessonIDs.first : nil
    }

    /// Returns the student IDs from the current selection.
    var selectedStudentIDs: Set<UUID> {
        Set(selectedCells.map(\.studentID))
    }

    func toggleSelection(student: CDStudent, lesson: CDLesson) {
        guard let sid = student.id, let lid = lesson.id else { return }
        let id = CellIdentifier(studentID: sid, lessonID: lid)
        if selectedCells.contains(id) {
            selectedCells.remove(id)
        } else {
            selectedCells.insert(id)
        }
    }

    func clearSelection() {
        if !selectedCells.isEmpty { selectedCells.removeAll() }
        isEditModeActive = false
    }

    func isSelected(student: CDStudent, lesson: CDLesson) -> Bool {
        guard let sid = student.id, let lid = lesson.id else { return false }
        return selectedCells.contains(CellIdentifier(studentID: sid, lessonID: lid))
    }

    // MARK: - Matrix Computation (delegated to ClassGridEngine)

    /// Builds over the full roster and the full area rather than the filtered subsets, so
    /// narrowing or widening a filter is a pure re-render with no Core Data work behind it.
    func recomputeMatrix(context: NSManagedObjectContext) {
        defer { recomputeStatusCounts() }
        guard !lessons.isEmpty else { matrixStates = [:]; return }
        self.matrixStates = ClassGridEngine.buildMatrix(
            students: rosterStudents,
            lessons: lessons,
            context: context
        )
    }

    /// Recounts the legend over what the grid shows. A pass over the visible cells'
    /// states already in memory, no fetch.
    func recomputeStatusCounts() {
        let counts = ChecklistStatusCounts(
            matrix: matrixStates,
            studentIDs: students.compactMap(\.id),
            lessonIDs: visibleLessons.compactMap(\.id)
        )
        if counts != statusCounts { statusCounts = counts }
        let summaries = ChecklistRowSummary.summaries(
            matrix: matrixStates,
            studentIDs: students.compactMap(\.id),
            lessonIDs: visibleLessons.compactMap(\.id)
        )
        if summaries != rowSummaries { rowSummaries = summaries }
    }

    /// After a change to one lesson's records: recomputes that lesson's row and the rows of
    /// the lessons that follow it, whose blocking reason reads it, and leaves every other
    /// row alone. Gives the same matrix `recomputeMatrix` would (pinned by
    /// `ChecklistIncrementalUpdateTests`), for a fetch of two or three lessons, not the area.
    func refreshRows(touching lessonID: UUID, context: NSManagedObjectContext) {
        guard !lessons.isEmpty, !matrixStates.isEmpty else {
            recomputeMatrix(context: context)
            return
        }
        var updated = matrixStates
        ClassGridEngine.rebuildRows(
            in: &updated,
            touching: [lessonID],
            students: rosterStudents,
            lessons: lessons,
            context: context
        )
        // One assignment, so observers see one change rather than one per cell.
        matrixStates = updated
        recomputeStatusCounts()
    }
}
