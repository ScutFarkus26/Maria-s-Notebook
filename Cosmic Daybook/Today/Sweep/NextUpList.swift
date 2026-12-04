//
//  NextUpList.swift
//  Cosmic Daybook
//
//  Next up (plan "Lessons essentials", step 5, board 1): the lessons waiting
//  with no date, longest wait first, each with "Add to today". Only Today's
//  lessons carry a date, so nothing here goes stale. A lesson the sweep sent
//  "Back to Next up" keeps its first wait, so it comes near the top.
//
//  Adding one puts it on today's calendar as an ordinary plan; the day check
//  on Today then says when the day passes the daily limit.
//

import CoreData
import Foundation

@MainActor
enum NextUpList {

    struct Row: Identifiable, Hashable {
        var id: String { objectID.uriRepresentation().absoluteString }
        let objectID: NSManagedObjectID
        let lessonID: String
        let lessonName: String
        /// "Math", or the lesson's area when the line doesn't know it.
        let subject: String
        let childCount: Int
        /// School-agnostic calendar days since the plan was made.
        let waitedDays: Int

        /// "Math · 2 children · waited 6 days"
        var detail: String {
            var parts = [String]()
            if !subject.isEmpty { parts.append(subject) }
            parts.append(UpNextWords.count(childCount, "child", "children"))
            switch waitedDays {
            case ..<1: parts.append("added today")
            case 1: parts.append("waited 1 day")
            default: parts.append("waited \(waitedDays) days")
            }
            return parts.joined(separator: " · ")
        }
    }

    /// How many rows show before "Show all".
    static let shownFirst = 4

    /// Every undated plan not yet given that names a child, longest wait first.
    static func rows(
        now: Date = Date(), subject: (String) -> String?, context: NSManagedObjectContext
    ) -> [Row] {
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(format: "scheduledFor == nil AND presentedAt == nil")
        let calendar = AppCalendar.shared
        let today = calendar.startOfDay(for: now)
        return context.safeFetch(request)
            .filter { !$0.isDeleted && !$0.isGiven && !$0.resolvedStudentIDs.isEmpty }
            .map { plan in
                let made = calendar.startOfDay(for: plan.createdAt ?? now)
                let waited = calendar.dateComponents([.day], from: made, to: today).day ?? 0
                return Row(
                    objectID: plan.objectID,
                    lessonID: plan.lessonID,
                    lessonName: plan.lesson?.name ?? plan.lessonTitleSnapshot ?? "A lesson",
                    subject: subject(plan.lessonID) ?? plan.lesson?.area ?? "",
                    childCount: plan.resolvedStudentIDs.count,
                    waitedDays: max(0, waited)
                )
            }
            .sorted { lhs, rhs in
                lhs.waitedDays != rhs.waitedDays
                    ? lhs.waitedDays > rhs.waitedDays
                    : lhs.lessonName.localizedCaseInsensitiveCompare(rhs.lessonName) == .orderedAscending
            }
    }

    enum AddError: LocalizedError {
        case gone, saveFailed

        var errorDescription: String? {
            switch self {
            case .gone: "This lesson is no longer waiting. Nothing was changed."
            case .saveFailed: "Couldn't add the lesson to today. Try again."
            }
        }
    }

    /// Puts the plan on `day` (today), in the morning with no set time.
    static func addToToday(
        _ row: Row, day: Date = Date(), context: NSManagedObjectContext, saveCoordinator: SaveCoordinator
    ) throws {
        guard let plan = context.existing(CDLessonAssignment.self, row.objectID),
              !plan.isDeleted, !plan.isGiven, plan.scheduledFor == nil else { throw AddError.gone }
        let transaction = ContextMutationTransaction(context: context)
        plan.schedule(onDay: AppCalendar.startOfDay(day))
        guard saveCoordinator.save(context, reason: "Adding a Next up lesson to today", alertOnFailure: false) else {
            transaction.rollback()
            throw AddError.saveFailed
        }
        transaction.commit()
        PresentationDetailUtilities.notifyInboxRefresh()
    }
}
