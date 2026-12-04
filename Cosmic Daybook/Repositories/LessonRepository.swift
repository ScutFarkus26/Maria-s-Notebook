//
//  LessonRepository.swift
//  Cosmic Daybook
//
//  Repository for CDLesson entity CRUD operations.
//

import Foundation
import OSLog
import CoreData

struct LessonRepository: SavingRepository {
    typealias Model = CDLesson
    private static let logger = Logger.lessons

    let context: NSManagedObjectContext
    let saveCoordinator: SaveCoordinator?

    init(context: NSManagedObjectContext, saveCoordinator: SaveCoordinator? = nil) {
        self.context = context
        self.saveCoordinator = saveCoordinator
    }

    // MARK: - Fetch

    /// Fetch a CDLesson by ID
    func fetchLesson(id: UUID) -> CDLesson? { fetch(id: id) }

    /// Fetch multiple Lessons with optional filtering and sorting
    func fetchLessons(
        predicate: NSPredicate? = nil,
        sortBy: [NSSortDescriptor] = [
            NSSortDescriptor(key: "area", ascending: true),
            NSSortDescriptor(key: "sequence", ascending: true),
            NSSortDescriptor(key: "sortIndex", ascending: true)
        ]
    ) -> [CDLesson] {
        let request = CDFetchRequest(CDLesson.self)
        request.predicate = predicate
        request.sortDescriptors = sortBy
        request.fetchBatchSize = 20
        return context.safeFetch(request)
    }

    /// Fetch child stories that branch off a given parent story
    func fetchChildStories(parentID: UUID) -> [CDLesson] {
        fetchLessons(predicate: NSPredicate(format: "parentStoryID == %@", parentID.uuidString))
    }

    // MARK: - Uniqueness

    /// A lesson name is unique within its sub-area (area + sequence). Names
    /// compare trimmed, case- and diacritic-insensitively — the same folding
    /// `find_lessons` and `create_lesson` use — so "Rectangle" and "rectangle "
    /// are one lesson. Parsha lessons are exempt: "Middle Girls" is filed
    /// fresh every week under a different `parshaKey`.
    enum CreationError: LocalizedError, Equatable {
        /// A lesson with this name already sits in the same sub-area.
        case duplicateName(existingID: UUID?, name: String, area: String, sequence: String)

        var errorDescription: String? {
            switch self {
            case let .duplicateName(_, name, area, sequence):
                let filing = sequence.trimmed().isEmpty ? area.trimmed() : "\(area.trimmed()) › \(sequence.trimmed())"
                return "\"\(name)\" is already in \(filing). Choose a different name."
            }
        }
    }

    /// The identity a lesson name has within the curriculum: its area,
    /// sub-area and name, each folded the way the Lessons screens compare them.
    nonisolated static func nameKey(name: String, area: String, sequence: String) -> String {
        [area, sequence, name].map { $0.folded() }.joined(separator: "|")
    }

    nonisolated static func nameKey(for lesson: CDLesson) -> String {
        nameKey(name: lesson.name, area: lesson.area, sequence: lesson.sequence)
    }

    /// Whether a lesson takes part in the name-uniqueness rule. Parsha lessons
    /// are keyed by week, not name, so they are left out on both sides. So are
    /// lessons merged into another (`isRetired`): two twins retired under one
    /// area share a name in its reserved sub-area, and the same-name fold
    /// would otherwise delete one of them. The Parsha exemption stayed when
    /// Parsha left the library (plan "Library essentials", Step 4): the
    /// launch fold (`DataCleanupService+LessonNameMerge`) reads this rule, and
    /// without it every week's "Middle Girls" under Parsha would merge into one.
    nonisolated static func participatesInNameUniqueness(_ lesson: CDLesson) -> Bool {
        participatesInNameUniqueness(parshaKey: lesson.parshaKey, sequence: lesson.sequence)
    }

    /// The same rule on the raw columns, for callers that read `parshaKey`
    /// and `sequence` without materialising the lesson.
    nonisolated static func participatesInNameUniqueness(parshaKey: String?, sequence: String?) -> Bool {
        (parshaKey ?? "").trimmed().isEmpty && !LessonRetirement.isRetiredSequence(sequence ?? "")
    }

    /// The lesson already filed under `name` in this sub-area, if any.
    /// `excluding` lets a rename check skip the lesson being renamed.
    func existingLesson(
        named name: String, area: String, sequence: String, excluding: CDLesson? = nil
    ) -> CDLesson? {
        let key = Self.nameKey(name: name, area: area, sequence: sequence)
        let request = CDFetchRequest(CDLesson.self)
        request.sortDescriptors = [NSSortDescriptor(key: "sortIndex", ascending: true)]
        return context.safeFetch(request).first { lesson in
            lesson !== excluding
                && !lesson.isDeleted
                && Self.participatesInNameUniqueness(lesson)
                && Self.nameKey(for: lesson) == key
        }
    }

    /// Refuses filing `lesson` as `name` in `area` › `sequence` when another
    /// lesson there already has that name, with Add Lesson's error. The
    /// lesson editor's Save and the drag to another sub-area call it before
    /// writing anything: the pair they used to make unchecked was folded into
    /// one lesson at the next launch (bug hunt 2026-10-12, #2). A filing that
    /// keeps the lesson's own name key isn't checked, so an edit to a pair
    /// filed before this check still saves; parsha lessons are exempt.
    func refuseDuplicateName(
        filing lesson: CDLesson, as name: String, area: String, sequence: String
    ) throws(CreationError) {
        guard Self.participatesInNameUniqueness(lesson),
              Self.nameKey(name: name, area: area, sequence: sequence) != Self.nameKey(for: lesson),
              let existing = existingLesson(named: name, area: area, sequence: sequence, excluding: lesson)
        else { return }
        throw .duplicateName(
            existingID: existing.id, name: name.trimmed(), area: area.trimmed(), sequence: sequence.trimmed()
        )
    }

    // MARK: - Create

    /// Create a new CDLesson.
    ///
    /// Refuses a name already used in the same sub-area (`CreationError.duplicateName`)
    /// so a sub-area entered twice no longer doubles every child's year plan.
    /// Pass `parshaKey` for a parsha lesson, which is exempt from that rule.
    @discardableResult
    func createLesson(
        name: String,
        area: String,
        sequence: String = "",
        section: String = "",
        writeUp: String = "",
        orderInSequence: Int = 0,
        sortIndex: Int = 0,
        source: LessonSource = .album,
        personalKind: PersonalLessonKind? = nil,
        defaultWorkKind: WorkKind? = nil,
        materials: String = "",
        purpose: String = "",
        ageRange: String = "",
        teacherNotes: String = "",
        lessonFormat: LessonFormat = .standard,
        parentStoryID: String? = nil,
        parshaKey: String? = nil
    ) throws -> CDLesson {
        let isParsha = !(parshaKey ?? "").trimmed().isEmpty
        if !isParsha, let existing = existingLesson(named: name, area: area, sequence: sequence) {
            throw CreationError.duplicateName(
                existingID: existing.id, name: name.trimmed(), area: area, sequence: sequence
            )
        }
        let lesson = CDLesson(context: context)
        lesson.parshaKey = parshaKey
        lesson.name = name
        lesson.area = area
        lesson.sequence = sequence
        lesson.section = section
        lesson.writeUp = writeUp
        lesson.orderInSequence = Int64(orderInSequence)
        lesson.sortIndex = Int64(sortIndex)
        lesson.source = source
        lesson.personalKind = personalKind
        lesson.defaultWorkKind = defaultWorkKind
        lesson.materials = materials
        lesson.purpose = purpose
        lesson.ageRange = ageRange
        lesson.teacherNotes = teacherNotes
        lesson.lessonFormat = lessonFormat
        lesson.parentStoryID = parentStoryID
        StrandService.assign(lesson)
        return lesson
    }

    // MARK: - Order

    /// The `orderInSequence` a new lesson takes to land after every lesson
    /// already in its sequence. Area and sequence match trimmed and in any
    /// case, as the Lessons screen groups them: a new lesson used to take 0,
    /// tying the sequence's first lesson, which drives the key-lesson rule
    /// and blocking.
    func nextOrderInSequence(area: String, sequence: String) -> Int {
        let key = BulkLessonInsertion.orderKey(area: area, sequence: sequence)
        let request = CDFetchRequest(CDLesson.self)
        let trimmedArea = area.trimmed()
        if !trimmedArea.isEmpty {
            // A superset in SQL, narrowed to the exact key below.
            request.predicate = NSPredicate(format: "area CONTAINS[c] %@", trimmedArea)
        }
        let highest = context.safeFetch(request)
            .filter { !$0.isDeleted && BulkLessonInsertion.orderKey(area: $0.area, sequence: $0.sequence) == key }
            .map { Int($0.orderInSequence) }
            .max()
        return (highest ?? -1) + 1
    }

    // MARK: - Delete

    /// Deletes the lesson with `id` and what goes with it (`LessonDeletion`):
    /// its planned presentations, open work and year-plan entries; given
    /// presentations and history stay. Edits already pending are saved first,
    /// so a failed save rolls back exactly the deletion. Only after the save
    /// succeeds are the lesson's files that nothing else uses handed to
    /// `trashFiles`; pass nil (the Sample Class) to leave every file alone.
    @discardableResult
    func deleteLesson(
        id: UUID,
        trashFiles: (([URL]) -> Void)? = { LessonFileStorage.moveToTrash($0) },
        save: (NSManagedObjectContext) throws -> Void = { try $0.save() }
    ) throws -> LessonDeletionSummary {
        if context.hasChanges { try save(context) }
        let plan = LessonDeletion.plan(for: id, in: context)
        guard !plan.lessons.isEmpty else { return LessonDeletionSummary() }
        LessonDeletion.apply(plan, in: context)
        do {
            try save(context)
        } catch {
            context.rollback()
            throw error
        }
        if let trashFiles {
            let unused = LessonFileStorage.unreferencedFiles(plan.filePaths, in: context)
            if !unused.isEmpty { trashFiles(unused) }
        }
        Self.logger.notice("Deleted a lesson: \(String(describing: plan.summary), privacy: .public)")
        return plan.summary
    }
}
