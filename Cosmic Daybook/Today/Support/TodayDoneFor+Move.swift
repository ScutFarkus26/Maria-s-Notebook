// TodayDoneFor+Move.swift
// Done for the Morning and Done for the Day's move, in one save, and its
// Undo (plan "Done for the morning"; the rules are in TodayDoneFor.swift).

import CoreData
import Foundation

extension TodayDoneFor {

    /// What a move changed, enough to put it back.
    struct Receipt {
        fileprivate let plans: [PlanSnapshot]
        fileprivate let entries: [(objectID: NSManagedObjectID, plannedDate: Date?)]
        fileprivate let meetings: [(objectID: NSManagedObjectID, date: Date?)]
        fileprivate let listOrder: [UpNextToken]?
        fileprivate let pinned: [UpNextToken]
        fileprivate let markedMorningOver: Bool
        fileprivate let markedDayDone: Bool
        /// The lessons an earlier Done for the Day today had moved, when there was one.
        fileprivate let dayDoneBefore: [UpNextToken]?
        fileprivate let today: Date
    }

    fileprivate struct PlanSnapshot {
        let objectID: NSManagedObjectID
        let stateRaw: String
        let scheduledFor: Date?
        let scheduledForDay: Date?

        init(_ plan: CDLessonAssignment) {
            objectID = plan.objectID
            stateRaw = plan.stateRaw
            scheduledFor = plan.scheduledFor
            scheduledForDay = plan.scheduledForDay
        }
    }

    /// Makes the move, in one save. `ledger` is Up next's (the Sample
    /// Class's own when `context` is the Sample Class's: `withRecords`).
    @MainActor
    static func apply(
        _ proposal: Proposal, ledger: UpNextLedger, context: NSManagedObjectContext,
        saveCoordinator: SaveCoordinator, calendar: Calendar = AppCalendar.shared
    ) throws -> Receipt {
        let ledger = ledger.withRecords(in: context)
        let (plans, entries) = moveLessons(proposal, context: context, calendar: calendar)
        let meetings = moveMeetings(proposal, calendar: calendar)
        let marks = markUpNext(proposal, ledger: ledger)
        let receipt = Receipt(
            plans: plans, entries: entries, meetings: meetings, listOrder: marks.listOrder, pinned: marks.pinned,
            markedMorningOver: marks.markedMorningOver, markedDayDone: marks.markedDayDone,
            dayDoneBefore: marks.dayDoneBefore, today: proposal.today
        )
        guard saveCoordinator.save(context, reason: "Done for the morning or day", alertOnFailure: false) else {
            restore(receipt, ledger: ledger, in: context)
            context.rollback()
            throw MoveError.saveFailed
        }
        PresentationDetailUtilities.notifyInboxRefresh()
        return receipt
    }

    /// The lessons to the afternoon half, or to the next school day's
    /// morning with their year-plan entries. Returns what they were.
    private static func moveLessons(
        _ proposal: Proposal, context: NSManagedObjectContext, calendar: Calendar
    ) -> ([PlanSnapshot], [(objectID: NSManagedObjectID, plannedDate: Date?)]) {
        var plans: [PlanSnapshot] = []
        var entries: [(objectID: NSManagedObjectID, plannedDate: Date?)] = []
        let afternoon = calendar.date(
            bySettingHour: DayPeriod.afternoon.baseHour, minute: 0, second: 0, of: proposal.today
        ) ?? proposal.today
        for plan in proposal.movingToAfternoon where !plan.isDeleted {
            plans.append(PlanSnapshot(plan))
            plan.schedule(for: afternoon, using: calendar)
        }
        let nextDay = calendar.startOfDay(for: proposal.nextDay)
        for plan in proposal.movingToNextDay where !plan.isDeleted {
            plans.append(PlanSnapshot(plan))
            plan.schedule(onDay: nextDay, using: calendar)
            guard let id = plan.id?.uuidString else { continue }
            entries += promotedEntries(into: id, context: context).map { ($0.objectID, $0.plannedDate) }
            YearPlanPromotionService.moveEntries(promotedInto: id, to: nextDay, context: context)
        }
        return (plans, entries)
    }

    /// Morning: a pinned meeting is unpinned, so Today places it in the
    /// afternoon. Day: to the next school day, its time cleared.
    private static func moveMeetings(
        _ proposal: Proposal, calendar: Calendar
    ) -> [(objectID: NSManagedObjectID, date: Date?)] {
        var meetings: [(objectID: NSManagedObjectID, date: Date?)] = []
        for meeting in proposal.meetings where !meeting.isDeleted {
            if proposal.kind == .morning && meeting.setMinute == nil { continue }
            meetings.append((meeting.objectID, meeting.date))
            if proposal.kind == .morning {
                meeting.setTime(minute: nil)
            } else {
                meeting.date = MeetingTime.date(day: proposal.nextDay, minute: nil, calendar: calendar)
            }
        }
        return meetings
    }

    /// What a move wrote in Up next's ledger, to put back.
    private struct UpNextMarks {
        let listOrder: [UpNextToken]?
        let pinned: [UpNextToken]
        let markedMorningOver: Bool
        let markedDayDone: Bool
        let dayDoneBefore: [UpNextToken]?
    }

    /// Up next: the moved lessons first, the doubles Danny asked for pinned,
    /// and the morning over, or the day done with the lessons it moved (Up
    /// next's Calendar ticks it).
    private static func markUpNext(
        _ proposal: Proposal, ledger: UpNextLedger
    ) -> UpNextMarks {
        let requested = proposal.lessons.compactMap { proposal.tokens[$0.objectID] }
        var listOrder: [UpNextToken]?
        if !requested.isEmpty, !proposal.currentOrder.isEmpty {
            listOrder = ledger.listOrder
            ledger.setListOrder(UpNextListOrder.reorder(
                proposal.currentOrder, requested: requested, pins: ledger.pins
            ))
        }
        var pinned: [UpNextToken] = []
        let pins = ledger.pins
        for id in proposal.pinning {
            guard let token = proposal.tokens[id], !pins.contains(where: { $0.sameLesson(as: token) }) else { continue }
            ledger.setPinned(true, token)
            pinned.append(token)
        }
        var markedMorningOver = false
        if proposal.kind == .morning, !ledger.morningOver(on: proposal.today) {
            ledger.setMorningOver(true, on: proposal.today, today: proposal.today)
            markedMorningOver = true
        }
        var markedDayDone = false
        var dayDoneBefore: [UpNextToken]?
        if proposal.kind == .day {
            // A second Done for the Day the same day adds its lessons to the first's.
            dayDoneBefore = ledger.daysDone[AppCalendar.startOfDay(proposal.today)]
            ledger.setDayDone(true, on: proposal.today, moved: (dayDoneBefore ?? []) + requested, today: proposal.today)
            markedDayDone = true
        }
        return UpNextMarks(
            listOrder: listOrder, pinned: pinned, markedMorningOver: markedMorningOver,
            markedDayDone: markedDayDone, dayDoneBefore: dayDoneBefore
        )
    }

    /// Puts everything back as it was.
    @MainActor
    static func undo(
        _ receipt: Receipt, ledger: UpNextLedger, context: NSManagedObjectContext, saveCoordinator: SaveCoordinator
    ) throws {
        restore(receipt, ledger: ledger.withRecords(in: context), in: context)
        guard saveCoordinator.save(context, reason: "Undo done for the morning or day", alertOnFailure: false) else {
            throw MoveError.undoSaveFailed
        }
        PresentationDetailUtilities.notifyInboxRefresh()
    }

    // MARK: - Private

    private static func promotedEntries(
        into assignmentID: String, context: NSManagedObjectContext
    ) -> [CDYearPlanEntry] {
        let request = CDFetchRequest(CDYearPlanEntry.self)
        request.predicate = NSPredicate(
            format: "promotedAssignmentID == %@ AND statusRaw == %@",
            assignmentID, YearPlanEntryStatus.promoted.rawValue
        )
        return context.safeFetch(request)
    }

    /// Writes the receipt's "before" back, without saving.
    private static func restore(_ receipt: Receipt, ledger: UpNextLedger, in context: NSManagedObjectContext) {
        for snapshot in receipt.plans {
            guard let plan = object(snapshot.objectID, CDLessonAssignment.self, in: context) else { continue }
            plan.stateRaw = snapshot.stateRaw
            plan.scheduledFor = snapshot.scheduledFor
            plan.scheduledForDay = snapshot.scheduledForDay
            plan.modifiedAt = Date()
        }
        for (objectID, plannedDate) in receipt.entries {
            guard let entry = object(objectID, CDYearPlanEntry.self, in: context) else { continue }
            entry.plannedDate = plannedDate
            entry.modifiedAt = Date()
        }
        for (objectID, date) in receipt.meetings {
            guard let meeting = object(objectID, CDScheduledMeeting.self, in: context) else { continue }
            meeting.date = date
        }
        if let listOrder = receipt.listOrder { ledger.setListOrder(listOrder) }
        for token in receipt.pinned { ledger.setPinned(false, token) }
        if receipt.markedMorningOver {
            ledger.setMorningOver(false, on: receipt.today, today: receipt.today)
        }
        if receipt.markedDayDone {
            let before = receipt.dayDoneBefore
            ledger.setDayDone(before != nil, on: receipt.today, moved: before ?? [], today: receipt.today)
        }
    }

    private static func object<T: NSManagedObject>(
        _ id: NSManagedObjectID, _ type: T.Type, in context: NSManagedObjectContext
    ) -> T? {
        guard let object = (try? context.existingObject(with: id)) as? T, !object.isDeleted else { return nil }
        return object
    }
}
