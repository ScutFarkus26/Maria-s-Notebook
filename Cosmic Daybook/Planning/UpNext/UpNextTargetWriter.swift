//
//  UpNextTargetWriter.swift
//  Cosmic Daybook
//
//  Plan a lesson (a target), shared by the sheet and MCP's `set_target`: a
//  new ordinary plan on the day Danny aims for, with its year-plan entries
//  promoted and its children's practice check-ins following it, as any plan
//  made in the app. A History lesson records what it counts as.
//

import CoreData
import Foundation

@MainActor
enum UpNextTargetWriter {

    enum TargetError: LocalizedError {
        case noLesson, noChildren, saveFailed

        var errorDescription: String? {
            switch self {
            case .noLesson: "Choose a lesson to plan."
            case .noChildren: "Choose at least one child."
            case .saveFailed: "Couldn't save the plan. Try again."
            }
        }
    }

    @discardableResult
    static func add(
        lessonID: UUID, children: [UUID], day: Date, countsAs: UpNextSubject?,
        context: NSManagedObjectContext, ledger: UpNextLedger = .synced, calendar: Calendar = AppCalendar.shared
    ) throws -> CDLessonAssignment {
        guard !children.isEmpty else { throw TargetError.noChildren }
        let plan = PresentationFactory.makeDraft(lessonID: lessonID, studentIDs: children, context: context)
        plan.schedule(onDay: day, using: calendar)
        YearPlanPromotionService.promoteMatchingEntries(into: plan, scheduledFor: day, context: context)
        PracticeCheckInTiming.followPlannedLessons([plan], in: context)
        guard context.safeSave() else {
            context.delete(plan)
            throw TargetError.saveFailed
        }
        if let countsAs, let id = plan.id?.uuidString {
            ledger.withRecords(in: context).setCountsAs(countsAs, planID: id)
            if context.hasChanges { _ = context.safeSave() }
        }
        return plan
    }
}
