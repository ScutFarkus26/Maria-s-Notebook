// PresentationQuickRecord.swift
// The everyday case in one click: Presented on a Ready row.
//
// Records today through `LessonRecorder` with its defaults (plan "Lessons
// essentials", step 1): everyone attendance says was there had it, an absent
// child stays planned, no work is made, and the next lesson in the strand is
// queued undated. Until 2026-12-04 it made practice when the lesson's
// progression rules asked for it; practice now comes only from the Given
// sheet's Practising chip. Undo takes all of it back; Details opens How It
// Went on the same record.

import CoreData
import Foundation

@MainActor
enum PresentationQuickRecord {
    struct Receipt {
        let undo: LessonRecorder.Undo
        let presentIDs: [UUID]
        let keptOnPlan: [UUID]
        let nextLessonQueued: Bool
    }

    static func record(
        _ assignment: CDLessonAssignment,
        lessons: [CDLesson],
        context: NSManagedObjectContext,
        saveCoordinator: SaveCoordinator,
        today: Date = Date()
    ) throws -> Receipt {
        let given = try LessonRecorder.give(
            assignment, on: AppCalendar.startOfDay(today), choices: LessonRecorder.Choices(),
            lessons: lessons, context: context, saveCoordinator: saveCoordinator, now: today
        )
        return Receipt(
            undo: given.undo,
            presentIDs: given.receipt.recorded,
            keptOnPlan: given.receipt.absent + given.receipt.notReady,
            nextLessonQueued: given.receipt.nextLessonQueued
        )
    }

    /// Takes back everything the click wrote, in one save.
    static func undo(
        _ receipt: Receipt,
        context: NSManagedObjectContext,
        saveCoordinator: SaveCoordinator
    ) throws {
        try LessonRecorder.undo(receipt.undo, context: context, saveCoordinator: saveCoordinator)
    }

    /// "Golden Beads: Addition recorded for Ava, Leo and Maya. Theo was absent
    /// and stays on the plan."
    static func message(for receipt: Receipt, lessonName: String, names: [UUID: String]) -> String {
        let present = PresentationSessionSummary.list(receipt.presentIDs.compactMap { names[$0] })
        var parts = ["\(lessonName) recorded for \(present)."]
        let kept = receipt.keptOnPlan.compactMap { names[$0] }
        if !kept.isEmpty {
            let verb = kept.count == 1 ? "was absent and stays" : "were absent and stay"
            parts.append("\(PresentationSessionSummary.list(kept)) \(verb) on the plan.")
        }
        return parts.joined(separator: " ")
    }
}
