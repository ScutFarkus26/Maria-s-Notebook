// LessonRecorder.swift
// The one way a planned lesson is recorded as given (plan "Lessons
// essentials", step 1).
//
// Every way in only gathers answers: Today's Given sheet, the end-of-day
// sweep, the presentation sheet's Record, a Ready row's one click, Claude's
// `record_presentation`, the command bar and Siri. This writes them:
//
//  - Each child on the plan gets one outcome (`LessonOutcome`). One with no
//    answer is Absent when that day's attendance says so, else Had it.
//  - Had it, Practising and Follow-up are recorded (`LifecycleService`); Not
//    ready and Absent are not: they stay planned, on an undated plan of
//    their own (`PresentationRecorder.keepOnPlan`), so they are Next up for it.
//  - Practising and Follow-up are the only things that make a work item: one
//    practice item ("Practice: <lesson>"), and/or one follow-up item titled
//    from the sheet's "What to do" line ("Follow up: <lesson>" when blank);
//    no due date, no steps, no check-in. Had it makes none. A child with both
//    is Practising on her record (`alsoFollowUp`); a follow-up she chose
//    herself is marked so (`WorkSourceContextType.childChoice`, "She chose").
//  - Everyone who had it is ready for the next lesson in the strand, and it
//    is queued for them undated (Next up), never dated from the year plan.
//  - Mastered marks them through `MasteryMarking` (closes their open work on
//    the lesson as Mastered).
//  - Earlier open practice the sheet showed is answered: Still going is a
//    "seen" log, Done closes it as Finished, Mastered marks that lesson.
//  - The note is a quick note tagged "to fill in" (`QuickNote`), which the
//    3:45 end-of-day chat picks up.
//
// `write` saves nothing, for a caller with its own save (Claude's batch);
// `give` wraps it in one save and hands back one Undo for all of it.
// `applyOutcomes` is the after-the-record half, for a caller that found the
// record its own way (`PresentationRecorder.resolvePlan`): Claude, the
// command bar and Siri. The presentation window's How It Went keeps its own
// commit (`PresentationSessionCommit`): it edits a lesson already given.

import CoreData
import Foundation

/// One child's answer on the Given sheet. The words are the sheet's.
nonisolated enum LessonOutcome: String, CaseIterable, Identifiable, Sendable {
    case hadIt, practising, followUp, notReady, absent

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hadIt: "Took part"
        case .practising: "Practising"
        case .followUp: "Follow-up"
        case .notReady: "Not ready"
        case .absent: "Away"
        }
    }

    /// Whether the child gets the lesson on her record.
    var isRecorded: Bool { self == .hadIt || self == .practising || self == .followUp }
}

/// The answer to a piece of earlier practice the sheet shows.
nonisolated enum PracticeAnswer: String, CaseIterable, Identifiable, Sendable {
    case done, stillGoing, setAside, mastered

    var id: String { rawValue }

    var title: String {
        switch self {
        case .stillGoing: "Keep practicing"
        case .done: "Done"
        case .setAside: "Set aside"
        case .mastered: "Mastered"
        }
    }
}

@MainActor
enum LessonRecorder {

    /// What the guide answered.
    struct Choices {
        /// Each child's outcome. A child left out is Absent when that day's
        /// attendance says so, otherwise Had it.
        var outcomes: [UUID: LessonOutcome] = [:]
        /// Children who also mastered it.
        var mastered: Set<UUID> = []
        /// Earlier open practice answered on the sheet, by work row.
        var earlierPractice: [NSManagedObjectID: PracticeAnswer] = [:]
        var note = ""
        /// The practice item's title; blank gives "Practice: <lesson>".
        var practiceTitle = ""
        /// The follow-up item's title (the sheet's "What to do"); blank gives
        /// "Follow up: <lesson>".
        var followUpTitle = ""
        /// Children with Practising who get the follow-up work as well.
        var alsoFollowUp: Set<UUID> = []
        /// Children whose follow-up work she chose herself.
        var childChose: Set<UUID> = []
        /// Lessons the next-lesson rule steps over (Up next's "not a lesson"
        /// marks); nil reads them from the synced ledger.
        var skipping: Set<String>?
        /// The "How did it go?" sheet's newer answers (`LessonFlowChoices`).
        var flow = LessonFlowChoices()

        init(
            outcomes: [UUID: LessonOutcome] = [:], mastered: Set<UUID> = [],
            earlierPractice: [NSManagedObjectID: PracticeAnswer] = [:], note: String = ""
        ) {
            self.outcomes = outcomes
            self.mastered = mastered
            self.earlierPractice = earlierPractice
            self.note = note
        }
    }

    /// What one Given wrote.
    struct Receipt: Equatable {
        var recorded: [UUID] = []
        var practising: [UUID] = []
        var followUp: [UUID] = []
        var notReady: [UUID] = []
        var absent: [UUID] = []
        var mastered: [UUID] = []
        var workCreated = 0
        var nextLessonQueued = false
        var practiceAnswered = 0
        var noteSaved = false
    }

    enum RecordError: LocalizedError, Equatable {
        case missingLesson
        case nobodyHadIt
        case everyoneAbsent
        case saveFailed
        case undoFailed

        var errorDescription: String? {
            switch self {
            case .missingLesson: "This lesson is no longer in the notebook. Nothing was recorded."
            case .nobodyHadIt: "Choose at least one child who had the lesson."
            case .everyoneAbsent: "Everyone on this lesson was absent, so nothing was recorded. It stays planned."
            case .saveFailed: "Couldn't record the lesson. Nothing was changed. Try again."
            case .undoFailed: "Couldn't undo that. Try again."
            }
        }
    }

    // MARK: - Outcomes

    /// Every planned child's outcome: her answer, else Absent when attendance
    /// marks her absent on `day`, else Had it.
    static func outcomes(
        for planned: [UUID], choices: Choices, on day: Date, context: NSManagedObjectContext
    ) -> [UUID: LessonOutcome] {
        let unanswered = Set(planned.filter { choices.outcomes[$0] == nil })
        let absent = unanswered.isEmpty
            ? []
            : PresentationRecorder.absentStudentIDs(on: day, among: unanswered, context: context)
        var result: [UUID: LessonOutcome] = [:]
        for id in planned {
            result[id] = choices.outcomes[id] ?? (absent.contains(id) ? .absent : .hadIt)
        }
        return result
    }

    // MARK: - Give

    /// Records the lesson and everything the guide answered, in one save.
    /// On a failed save nothing is left behind. The `Undo` takes it all back.
    @discardableResult
    static func give(
        _ assignment: CDLessonAssignment,
        on day: Date,
        choices: Choices,
        lessons: [CDLesson]? = nil,
        context: NSManagedObjectContext,
        saveCoordinator: SaveCoordinator,
        now: Date = Date(),
        alsoWrite: (() throws -> Void)? = nil
    ) throws -> (receipt: Receipt, undo: Undo) {
        let before = Undo.pending(in: context)
        let previous = context.undoManager
        let manager = UndoManager()
        manager.groupsByEvent = false
        context.undoManager = manager
        manager.beginUndoGrouping()
        defer { context.undoManager = previous }

        // Present again is also copied to key-value storage, which the undo
        // below doesn't reach.
        let presentAgain = PresentAgainCopy(choices.flow)

        func takeBack() {
            context.processPendingChanges()
            if manager.groupingLevel > 0 { manager.endUndoGrouping() }
            if manager.canUndo { manager.undo() }
            context.processPendingChanges()
            presentAgain.takeBack(presentAgain.added())
        }

        let receipt: Receipt
        do {
            try alsoWrite?()
            receipt = try write(
                assignment, on: day, choices: choices, lessons: lessons, context: context, now: now
            )
        } catch {
            takeBack()
            throw error
        }
        context.processPendingChanges()
        manager.endUndoGrouping()
        var undo: Undo
        do {
            undo = try Undo(capturing: context, pendingBefore: before)
            let added = presentAgain.added()
            if !added.isEmpty { undo.presentAgainCopy = (presentAgain, added) }
        } catch {
            takeBack()
            throw RecordError.saveFailed
        }
        // The caller shows `RecordError.saveFailed`, so the global alert stays quiet.
        guard saveCoordinator.save(context, reason: "Recording a lesson as given", alertOnFailure: false) else {
            takeBack()
            throw RecordError.saveFailed
        }
        PresentationDetailUtilities.notifyInboxRefresh()
        LessonQuickNoteTarget.shared.lastGivenID = assignment.id
        return (receipt, undo)
    }

    /// Takes back one `give`, in one save. On a failed save the context is
    /// left as it was before the undo.
    static func undo(_ undo: Undo, context: NSManagedObjectContext, saveCoordinator: SaveCoordinator) throws {
        guard !undo.isEmpty else { throw RecordError.undoFailed }
        let transaction = ContextMutationTransaction(context: context)
        undo.apply(to: context)
        guard saveCoordinator.save(context, reason: "Undoing a lesson given", alertOnFailure: false) else {
            transaction.rollback()
            throw RecordError.undoFailed
        }
        transaction.commit()
        if let copy = undo.presentAgainCopy { copy.copy.takeBack(copy.added) }
        PresentationDetailUtilities.notifyInboxRefresh()
    }

    // MARK: - Write

    /// Everything `give` writes, unsaved. See the file header.
    @discardableResult
    static func write(
        _ assignment: CDLessonAssignment,
        on day: Date,
        choices: Choices,
        lessons: [CDLesson]? = nil,
        context: NSManagedObjectContext,
        now: Date = Date()
    ) throws -> Receipt {
        guard let lesson = assignment.lesson, !assignment.isDeleted else { throw RecordError.missingLesson }
        addJoined(choices.flow.joined, to: assignment, context: context)
        let planned = assignment.resolvedStudentIDs
        let outcome = outcomes(for: planned, choices: choices, on: day, context: context)
        let hadIt = planned.filter { outcome[$0]?.isRecorded == true }
        guard !hadIt.isEmpty else {
            throw planned.allSatisfy({ outcome[$0] == .absent }) && !planned.isEmpty
                ? RecordError.everyoneAbsent : RecordError.nobodyHadIt
        }
        var receipt = Receipt(planned: planned, outcome: outcome, alsoFollowUp: choices.alsoFollowUp)

        // The children who didn't have it stay planned, undated, on a plan of their own.
        let left = Set(receipt.notReady + receipt.absent)
        if !left.isEmpty {
            PresentationRecorder.keepOnPlan(
                left, takenOffOf: assignment, lesson: lesson, keeping: hadIt, context: context
            )
        }

        // The record. A lesson already given is an edit: it keeps its day.
        let edit = assignment.isPresented
        _ = try LifecycleService.recordPresentation(
            from: assignment,
            presentedAt: edit ? (assignment.presentedAt ?? AppCalendar.startOfDay(day)) : AppCalendar.startOfDay(day),
            modelContext: context,
            followExistingRows: !edit
        )
        assignment.needsAnotherPresentation = false

        let applied = try applyOutcomes(
            assignment, lesson: lesson, decisions: decisions(hadIt, outcome: outcome),
            practiceTitle: choices.practiceTitle,
            followUpTitle: choices.followUpTitle,
            alsoFollowUp: Set(hadIt.filter { outcome[$0] == .practising && choices.alsoFollowUp.contains($0) }),
            childChose: choices.childChose,
            lessons: lessons, skipping: choices.skipping, context: context, now: now
        )
        receipt.workCreated = applied.workCount
        receipt.nextLessonQueued = applied.nextLessonQueued

        let mastered = hadIt.filter(choices.mastered.contains)
        if !mastered.isEmpty, let lessonID = lesson.id {
            MasteryMarking.mark(mastered, lessonID: lessonID, on: day, in: context)
            receipt.mastered = mastered
        }

        receipt.practiceAnswered = try answerEarlierPractice(choices.earlierPractice, on: day, context: context)

        applyFlow(choices.flow, assignment: assignment, recorded: hadIt, on: day, context: context)
        // Not ready by her answer: Up next may already have taken her off its own plan.
        let notReady = Set(choices.outcomes.filter { $0.value == .notReady }.keys).union(receipt.notReady)
        applyNotReady(
            choices.flow, notReady: notReady, lesson: lesson, on: day, given: assignment, now: now,
            context: context
        )

        let note = choices.note.trimmed()
        if !note.isEmpty {
            _ = QuickNote.insert(body: note, presentation: assignment, students: hadIt, context: context, now: now)
            receipt.noteSaved = true
        }
        return receipt
    }

    /// Each recorded child's decision: practice for Practising, follow-up
    /// work for Follow-up, ready for the next lesson for Had it.
    private static func decisions(
        _ hadIt: [UUID], outcome: [UUID: LessonOutcome]
    ) -> [UUID: CaptureFollowUp] {
        Dictionary(
            hadIt.map { id -> (UUID, CaptureFollowUp) in
                switch outcome[id] {
                case .practising: (id, .practice)
                case .followUp: (id, .followUpWork)
                default: (id, .readyForNextLesson)
                }
            },
            uniquingKeysWith: { first, _ in first }
        )
    }
}

extension LessonRecorder.Receipt {

    /// Who was recorded, practising, following up, not ready and away.
    init(planned: [UUID], outcome: [UUID: LessonOutcome], alsoFollowUp: Set<UUID>) {
        recorded = planned.filter { outcome[$0]?.isRecorded == true }
        practising = recorded.filter { outcome[$0] == .practising }
        followUp = recorded.filter { outcome[$0] == .followUp || alsoFollowUp.contains($0) }
        notReady = planned.filter { outcome[$0] == .notReady }
        absent = planned.filter { outcome[$0] == .absent }
    }
}
