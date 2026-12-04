import CoreData
import Foundation

extension CommandBarViewModel {
    /// Persists the reviewed proposal as one confirmed operation. Parsing never
    /// calls this method; only the review screen's save button does.
    /// - Parameter presentedAt: when given, overrides the day on the proposal.
    ///   Otherwise the presentation and the notes are saved on the proposal's
    ///   `presentedOn` (the day she said or picked): now if that's today, the
    ///   start of the day if it's earlier.
    @discardableResult
    func saveCaptureProposal(
        context: NSManagedObjectContext,
        saveCoordinator: SaveCoordinator,
        presentedAt: Date? = nil
    ) throws -> CaptureSaveReceipt {
        guard let proposal = captureProposal else {
            throw CaptureSaveError.invalid("There's nothing to save yet.")
        }
        let presentedAt = presentedAt ?? CaptureDateParser.moment(on: proposal.presentedOn, now: Date())
        if let validationMessage = captureValidationMessage {
            throw CaptureSaveError.invalid(validationMessage)
        }

        let studentIDs = proposal.studentIDs
        let students = try fetchStudents(ids: studentIDs, context: context)
        guard students.count == Set(studentIDs).count else {
            throw CaptureSaveError.studentMissing
        }

        let receipt = try performAtomicCaptureSave(
            context: context,
            saveCoordinator: saveCoordinator
        ) {
            try persistCapture(
                proposal,
                students: students,
                presentedAt: presentedAt,
                context: context
            )
        }
        addToRecent(proposal.rawText)
        // The note lists reload on this, as they do for the note editors; a
        // capture's notes stayed hidden until the next note saved (bug hunt
        // 2026-10-11 #48). One post for the save, however many notes.
        if let firstNoteID = receipt.noteIDs.first {
            NotificationCenter.default.post(name: .noteDidSave, object: firstNoteID)
        }
        return receipt
    }

    private func performAtomicCaptureSave<Result>(
        context: NSManagedObjectContext,
        saveCoordinator: SaveCoordinator,
        changes: () throws -> Result
    ) throws -> Result {
        // A shared view context can contain unrelated edits. A temporary undo
        // manager records only the mutations made by this reviewed capture.
        context.processPendingChanges()
        let previousUndoManager = context.undoManager
        let operationUndoManager = UndoManager()
        operationUndoManager.groupsByEvent = false
        context.undoManager = operationUndoManager
        operationUndoManager.beginUndoGrouping()
        var groupingIsOpen = true

        defer { context.undoManager = previousUndoManager }

        do {
            let result = try changes()
            context.processPendingChanges()
            operationUndoManager.endUndoGrouping()
            groupingIsOpen = false

            // The review screen shows its own message, so the global alert stays quiet.
            guard saveCoordinator.save(
                context, reason: "saving the reviewed classroom capture", alertOnFailure: false
            ) else {
                throw CaptureSaveError.saveFailed
            }
            return result
        } catch {
            if groupingIsOpen {
                context.processPendingChanges()
                operationUndoManager.endUndoGrouping()
            }
            if operationUndoManager.canUndo {
                operationUndoManager.undo()
                context.processPendingChanges()
            }
            throw error
        }
    }

    private func persistCapture(
        _ proposal: CaptureProposal,
        students: [CDStudent],
        presentedAt: Date,
        context: NSManagedObjectContext
    ) throws -> CaptureSaveReceipt {
        guard proposal.recordsPresentation else {
            let notes = makeStandaloneObservationNotes(proposal: proposal, context: context)
            // "Yesterday Maya…" is a note about yesterday.
            notes.forEach { $0.createdAt = presentedAt }
            return CaptureSaveReceipt(presentationID: nil, noteIDs: notes.compactMap(\.id), workCount: 0)
        }

        return try persistPresentationCapture(
            proposal,
            students: students,
            presentedAt: presentedAt,
            context: context
        )
    }

    private func persistPresentationCapture(
        _ proposal: CaptureProposal,
        students: [CDStudent],
        presentedAt: Date,
        context: NSManagedObjectContext
    ) throws -> CaptureSaveReceipt {
        guard let lessonID = proposal.lessonID,
              let lesson = try fetchLesson(id: lessonID, context: context) else {
            throw CaptureSaveError.lessonMissing
        }

        let assignment = try resolvePresentation(CapturePresentationRequest(
            lesson: lesson,
            studentIDs: proposal.studentIDs,
            students: students,
            presentedAt: presentedAt,
            context: context
        ))
        guard let presentationID = assignment.id else {
            throw CaptureSaveError.saveFailed
        }

        let observations = Dictionary(proposal.studentEntries.map {
            ($0.studentID, $0.observation)
        }, uniquingKeysWith: { first, _ in first })
        let notes = try PresentationOutcomePersistenceService.persistObservations(
            groupObservation: proposal.groupObservation,
            studentObservations: observations,
            studentIDs: proposal.studentIDs,
            presentationID: presentationID,
            // The notes are about the day the lesson was given.
            observedOn: presentedAt,
            context: context
        )
        let workCount = try persistFollowUps(
            proposal.studentEntries, assignment: assignment, lesson: lesson, context: context
        )

        return CaptureSaveReceipt(
            presentationID: presentationID,
            noteIDs: notes.compactMap(\.id),
            workCount: workCount
        )
    }

    /// The presentation this capture lands on, by the app's one rule
    /// (`PresentationRecorder.resolvePlan`, R12): saving the same capture twice
    /// edits the presentation already given that day rather than making a
    /// second one, and a plan holding these children and others is split.
    private func resolvePresentation(
        _ request: CapturePresentationRequest
    ) throws -> CDLessonAssignment {
        guard request.lesson.id != nil else {
            throw CaptureSaveError.lessonMissing
        }
        let resolved = PresentationRecorder.resolvePlan(
            lesson: request.lesson, present: request.students, on: request.presentedAt, context: request.context
        )
        return try PresentationRecorder.recordResolved(resolved, on: request.presentedAt, context: request.context)
    }

    /// The guide's decisions, written the way Today's Given writes them
    /// (`LessonRecorder.applyOutcomes`): work with no due date or check-in,
    /// and the next lesson in the strand queued undated for every child ready
    /// for it. A child with no decision is left as she is.
    private func persistFollowUps(
        _ entries: [StudentCaptureProposal],
        assignment: CDLessonAssignment,
        lesson: CDLesson,
        context: NSManagedObjectContext
    ) throws -> Int {
        try LessonRecorder.applyOutcomes(
            assignment,
            lesson: lesson,
            entries: entries.map {
                CaptureFollowUpPersistence.Entry(
                    studentID: $0.studentID,
                    observation: $0.observation,
                    followUp: $0.followUp,
                    followUpDetail: $0.followUpDetail
                )
            },
            context: context
        ).workCount
    }
}

private struct CapturePresentationRequest {
    let lesson: CDLesson
    let studentIDs: [UUID]
    let students: [CDStudent]
    let presentedAt: Date
    let context: NSManagedObjectContext
}

struct CapturePersistenceContext {
    let lessonID: UUID
    let lessonName: String
    let presentationID: UUID
    let context: NSManagedObjectContext
}
