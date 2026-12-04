// LessonsRootViewReordering.swift
// Moving lessons and strands, and Give, for LessonsRootView.
//
// A move goes through the same pieces Claude's `reorder_lessons` and the
// lesson editor use: `LessonSequenceOrdering` renumbers the whole strand
// (notes and lessons a chip hides included, so nothing keeps a stale
// number), `LessonRepository.rebuildSortIndex` renumbers the area, and one
// save follows.

import SwiftUI
import CoreData

extension LessonsRootView {

    // MARK: - Strands (the Overview)

    /// Applies a reorder the Overview map expressed as the new order of one
    /// area's *visible* sequence names, folded into the area's full saved order.
    func applySequenceOrder(_ visibleOrder: [String], in area: String) {
        let trimmedArea = area.trimmed()
        guard !trimmedArea.isEmpty else { return }

        // Through SubAreaOrder so the unfiled band keeps the place it was given.
        let named = LessonsViewModel().groups(for: trimmedArea, lessons: lessons)
        guard let full = SubAreaOrder.applying(
            visibleOrder: visibleOrder, toNamed: named, area: trimmedArea, in: viewContext
        ) else { return }

        // The strands' places save first; the key-value copy follows only if they did.
        guard SubAreaOrder.save(full, area: trimmedArea, in: viewContext, using: {
            saveCoordinator.save($0, reason: "Reorder sub-areas")
        }) else { return }
        FilterOrderStore.resetCache()
        reloadAll()
    }

    // MARK: - Lessons in a strand

    /// Every lesson and note of the strand the middle column shows, whatever a chip hides.
    private func shownStrandLessons() -> (area: String, lessons: [CDLesson])? {
        guard case .strand(let area, let name) = model.source else { return nil }
        let label = name.trimmed().isEmpty ? LessonRepository.ungroupedSequenceLabel : name
        let live = dependencies.lessonCatalog.all.filter { !$0.isDeleted && !$0.isRetired }
        return (area, LessonRepository.lessonsInSequence(label, area: area, from: live))
    }

    /// A row dragged onto another of its strand.
    func moveLesson(_ movedID: UUID, onto targetID: UUID) {
        guard let strand = shownStrandLessons(),
              LessonSequenceOrdering.move(movedID, onto: targetID, in: strand.lessons) else { return }
        saveOrder(inArea: strand.area)
    }

    /// Move Up / Move Down.
    func stepLesson(_ lesson: CDLesson, by offset: Int) {
        guard let id = lesson.id, let strand = shownStrandLessons(),
              LessonSequenceOrdering.step(id, by: offset, in: strand.lessons) else { return }
        saveOrder(inArea: strand.area)
    }

    private func saveOrder(inArea area: String) {
        LessonRepository.rebuildSortIndex(forArea: area, from: dependencies.lessonCatalog.all)
        saveCoordinator.save(viewContext, reason: "Reorder lessons")
        reloadAll()
    }

    // MARK: - Insert CDLesson After Another

    /// Repositions a newly-created lesson to sit immediately after `source` in its sequence,
    /// then renumbers `orderInSequence` so the new lesson lands exactly where the user expects.
    func insertLessonAfter(newLesson: CDLesson, after source: CDLesson) {
        guard let sourceID = source.id, let newID = newLesson.id, sourceID != newID else { return }
        let label = source.sequence.trimmed().isEmpty ? LessonRepository.ungroupedSequenceLabel : source.sequence
        // The just-created lesson may or may not be in the catalog yet: take it
        // out and put it back by position, so the order is right either way.
        var inSequence = LessonRepository.lessonsInSequence(
            label, area: source.area, from: dependencies.lessonCatalog.all.filter { !$0.isDeleted }
        ).filter { $0.id != newID }
        guard let sourceIndex = inSequence.firstIndex(where: { $0.id == sourceID }) else { return }
        inSequence.insert(newLesson, at: sourceIndex + 1)
        LessonSequenceOrdering.renumber(inSequence)
        LessonRepository.rebuildSortIndex(forArea: source.area, from: dependencies.lessonCatalog.all)
        saveCoordinator.save(viewContext, reason: "Reorder lesson sequence")
    }

    // MARK: - Give

    /// Give: the children Up next has it next for get the plan they're on (or
    /// a new one, through the check every planning path shares, so no child
    /// gets a second), opened in the presentation sheet to give and record.
    /// With no one up next, the Give Lesson sheet chooses the children.
    func give(_ lesson: CDLesson) {
        guard lesson.isGivable else { return }
        let childIDs = Set((lesson.id.flatMap { model.nextByLesson[$0.uuidString]?.childIDs } ?? [])
            .compactMap(UUID.init(uuidString:)))
        guard !childIDs.isEmpty,
              let result = Self.filePlan(for: lesson, studentIDs: childIDs, purpose: nil, in: viewContext)
        else {
            lessonToSchedule = lesson
            return
        }
        if result.isNew {
            result.plan.syncSnapshotsFromRelationships()
            saveCoordinator.save(viewContext, reason: "Plan from the library's Give")
        }
        presentationToOpen = result.plan
    }

    // MARK: - Open strands (Step 6)

    /// Plan group of N: the children who asked for the card's lesson on one
    /// plan (`StrandGroupPlanner`), opened in the presentation sheet.
    func planGroup(_ card: StrandInterest.Card) {
        guard let lesson = card.groupLesson, let lessonID = UUID(uuidString: lesson.id) else { return }
        guard let plan = StrandGroupPlanner.planGroup(
            lessonID: lessonID, children: Set(card.group.map(\.id)), in: viewContext
        ) else {
            ToastService.shared.show("Couldn't plan the group. Try again.", type: .error, duration: 4)
            return
        }
        reloadAll()
        presentationToOpen = plan
    }

    /// Add a child: Mark ready for the card's lesson.
    func addAsk(to card: StrandInterest.Card, children: Set<UUID>) {
        guard let lesson = card.addTarget, let lessonID = UUID(uuidString: lesson.id) else { return }
        let message = StrandGroupPlanner.markReady(
            lessonID: lessonID, lessonName: lesson.name, children: Array(children), names: model.roster,
            in: viewContext
        )
        reloadAll()
        ToastService.shared.show(message, type: .info, duration: 3)
    }

    func lessonScheduleSheet(_ lesson: CDLesson) -> some View {
        SchedulePresentationSheet(
            lesson: lesson,
            onPlan: { studentIDs, purpose in
                planPresentation(for: lesson, studentIDs: studentIDs, purpose: purpose)
            },
            onCancel: { lessonToSchedule = nil }
        )
    }

    func planPresentation(for lesson: CDLesson, studentIDs: Set<UUID>, purpose: RepeatPurpose? = nil) {
        defer { lessonToSchedule = nil }
        guard let result = Self.filePlan(
            for: lesson, studentIDs: studentIDs, purpose: purpose, in: viewContext
        ) else { return }
        guard result.isNew else {
            ToastService.shared.show(
                PresentationPlanner.alreadyPlannedMessage(purpose: purpose), type: .info, duration: 4
            )
            return
        }
        saveCoordinator.save(viewContext, reason: "Plan presentation")
    }

    /// Files the draft the schedule sheet asked for through the check every
    /// planning path shares, so a child already waiting for the lesson stays
    /// on the plan she's on: planning Maya and Eli when Maya has a draft makes
    /// one for Eli alone. This path matched only a draft naming exactly the
    /// same children, and made Maya a second one (bug hunt 2026-10-12, #32).
    /// Nothing is saved.
    static func filePlan(
        for lesson: CDLesson, studentIDs: Set<UUID>, purpose: RepeatPurpose?, in viewContext: NSManagedObjectContext
    ) -> PresentationPlanner.PlanResult? {
        PresentationPlanner.planOrReuse(lesson: lesson, studentIDs: studentIDs, purpose: purpose, in: viewContext)
    }
}
