//
//  LessonEditDraft.swift
//  Cosmic Daybook
//
//  The lesson card's edit fields, held apart from the lesson until Save.
//
//  The draft remembers which lesson it was filled from, and Save writes it to
//  that lesson only. The Lessons pane once kept one card's state while the
//  guide clicked another lesson's pill, so Save wrote lesson A's name and
//  notes over lesson B (bug hunt 2026-10-10, #39). The pane now resets per
//  lesson; this is the second lock on the same door.
//
//  A move to another area or sub-area lands the lesson last there, as Add
//  Lesson and a drag do; it kept its old number and tied with or jumped
//  ahead of the lessons already there (bug hunt 2026-11-03, #7), and both
//  areas' `sortIndex` is rebuilt, as Claude's tools and a drag rebuild it
//  (domain-logic review A15). The prerequisites list is edited here too
//  (review A6). The old single Pages file had an Import… and Remove here
//  until it was retired (plan "Library essentials", Step 4): a lesson's files
//  are all on its Files card now.
//

import CoreData
import Foundation
import OSLog

struct LessonEditDraft: Equatable {
    /// The lesson these values came from; `apply(to:)` refuses any other.
    private(set) var lessonID: UUID?
    /// The lesson's stored personal kind, which may be unset; `personalKind`
    /// below is what the picker shows.
    private var storedPersonalKindRaw: String?
    /// What `restore` puts back: the draft has no field for these, but Save
    /// changes them (a move renumbers).
    private var storedOrderInSequence: Int64 = 0
    private var storedSortIndex: Int64 = 0
    private var storedPrerequisiteLessonIDs = ""
    /// The strand the lesson was filed under; Save points it at the new one
    /// (`StrandService.assign`).
    private var storedStrandID: String?

    var name = ""
    var area = ""
    var sequence = ""
    var section = ""
    var writeUp = ""
    var suggestedFollowUpWork = ""
    var source: LessonSource = .album
    var personalKind: PersonalLessonKind = .personal
    var materials = ""
    var purpose = ""
    var ageRange = ""
    var teacherNotes = ""
    var lessonFormat: LessonFormat = .standard
    var parentStoryID: UUID?
    var practiceOverride: ProgressionOverride = .inherit
    var confirmationOverride: ProgressionOverride = .inherit
    var isKeyLesson = false
    /// Lessons from other sequences to have first, in the order listed. A
    /// missing one reads "Check first: <lesson> not yet presented" wherever
    /// readiness is shown (`ReadyForNextEngine.PrerequisiteRecord`).
    var prerequisiteLessonIDs: [UUID] = []

    init() {}

    /// The lesson's values as they stand.
    init(lesson: CDLesson) {
        lessonID = lesson.id
        name = lesson.name
        area = lesson.area
        sequence = lesson.sequence
        section = lesson.section
        writeUp = lesson.writeUp
        suggestedFollowUpWork = lesson.suggestedFollowUpWork
        source = lesson.source
        storedPersonalKindRaw = lesson.personalKindRaw
        personalKind = lesson.personalKind ?? .personal
        materials = lesson.materials
        purpose = lesson.purpose
        ageRange = lesson.ageRange
        teacherNotes = lesson.teacherNotes
        lessonFormat = lesson.lessonFormat
        parentStoryID = lesson.parentStoryUUID
        practiceOverride = lesson.practiceOverride
        confirmationOverride = lesson.confirmationOverride
        isKeyLesson = lesson.isKeyLesson
        storedOrderInSequence = lesson.orderInSequence
        storedSortIndex = lesson.sortIndex
        storedPrerequisiteLessonIDs = lesson.prerequisiteLessonIDs
        prerequisiteLessonIDs = lesson.prerequisiteLessonUUIDs
        storedStrandID = lesson.strandID
    }

    /// Whether this draft was filled from `lesson`.
    func belongs(to lesson: CDLesson) -> Bool {
        lessonID != nil && lessonID == lesson.id
    }

    /// Writes the draft to the lesson it came from, trimming the one-line
    /// fields. Returns false, touching nothing, for any other lesson; throws,
    /// touching nothing, when the new name or sub-area would file it beside a
    /// lesson of the same name (`LessonRepository.refuseDuplicateName`).
    @discardableResult
    func apply(to lesson: CDLesson) throws(LessonRepository.CreationError) -> Bool {
        guard belongs(to: lesson) else { return false }
        let previousArea = lesson.area
        let moves = movesFiling(of: lesson)
        if let context = lesson.managedObjectContext {
            let repository = LessonRepository(context: context)
            try repository.refuseDuplicateName(
                filing: lesson, as: name.trimmed(), area: area.trimmed(), sequence: sequence.trimmed()
            )
            // Counted before the lesson takes its new filing, so it isn't
            // counted among the lessons it lands after.
            if moves {
                lesson.orderInSequence = Int64(repository.nextOrderInSequence(area: area, sequence: sequence))
            }
        }
        lesson.name = name.trimmed()
        lesson.area = area.trimmed()
        lesson.sequence = sequence.trimmed()
        StrandService.assign(lesson)
        lesson.section = section.trimmed()
        lesson.writeUp = writeUp
        lesson.suggestedFollowUpWork = suggestedFollowUpWork
        lesson.source = source
        lesson.personalKind = source == .personal ? personalKind : nil
        lesson.materials = materials
        lesson.purpose = purpose.trimmed()
        lesson.ageRange = ageRange.trimmed()
        lesson.teacherNotes = teacherNotes
        lesson.lessonFormat = lessonFormat
        lesson.parentStoryUUID = lessonFormat == .story ? parentStoryID : nil
        lesson.practiceOverride = practiceOverride
        lesson.confirmationOverride = confirmationOverride
        lesson.isKeyLesson = isKeyLesson
        let prerequisites = prerequisiteLessonIDs.filter { $0 != lesson.id }
        if prerequisites != lesson.prerequisiteLessonUUIDs { lesson.prerequisiteLessonUUIDs = prerequisites }
        if moves, let context = lesson.managedObjectContext {
            Self.rebuildSortIndex(areas: [previousArea, lesson.area], in: context)
        }
        return true
    }

    /// Rebuilds the area-wide `sortIndex` of each area named, once per area
    /// (`LessonRepository.rebuildSortIndex`). Does not save.
    static func rebuildSortIndex(areas: [String], in context: NSManagedObjectContext) {
        let lessons = context.safeFetch(CDFetchRequest(CDLesson.self))
        var rebuilt: [String] = []
        for area in areas where !rebuilt.contains(where: { LessonRepository.sameFiling($0, area) }) {
            LessonRepository.rebuildSortIndex(forArea: area, from: lessons)
            rebuilt.append(area)
        }
    }

    /// Whether Save files the lesson in another area or sub-area, matched
    /// trimmed and in any case as the Lessons screen groups them.
    func movesFiling(of lesson: CDLesson) -> Bool {
        BulkLessonInsertion.orderKey(area: area, sequence: sequence)
            != BulkLessonInsertion.orderKey(area: lesson.area, sequence: lesson.sequence)
    }

    /// Puts back exactly what `init(lesson:)` read, so a failed save leaves
    /// the lesson as it was on disk rather than holding unsaved edits that
    /// the next unrelated save would write.
    func restore(_ lesson: CDLesson) {
        guard belongs(to: lesson) else { return }
        lesson.name = name
        lesson.area = area
        lesson.sequence = sequence
        lesson.section = section
        lesson.writeUp = writeUp
        lesson.suggestedFollowUpWork = suggestedFollowUpWork
        lesson.source = source
        lesson.personalKindRaw = storedPersonalKindRaw
        lesson.materials = materials
        lesson.purpose = purpose
        lesson.ageRange = ageRange
        lesson.teacherNotes = teacherNotes
        lesson.lessonFormat = lessonFormat
        lesson.parentStoryUUID = parentStoryID
        lesson.practiceOverride = practiceOverride
        lesson.confirmationOverride = confirmationOverride
        lesson.isKeyLesson = isKeyLesson
        lesson.orderInSequence = storedOrderInSequence
        lesson.sortIndex = storedSortIndex
        lesson.prerequisiteLessonIDs = storedPrerequisiteLessonIDs
        lesson.strandID = storedStrandID
        if let context = lesson.managedObjectContext { StrandService.dropUnsavedOrphans(in: context) }
    }
}
