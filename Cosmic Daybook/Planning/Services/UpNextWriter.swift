//
//  UpNextWriter.swift
//  Cosmic Daybook
//
//  Puts today's Up next picks on the calendar, once each school day, as
//  ordinary planned presentations, so the record, the Daybook Assistant and
//  the 3:45 check read them like any other plan. The rest of the week is
//  never written.
//
//  It only ever adds. It never closes, discards or records a plan, and it
//  touches an existing plan only to bring one Danny said was not given (or
//  one of its own it sent back to the Inbox) to today, for exactly the same
//  children (as `schedule_presentation` moves a plan for the same lesson and
//  children). A plan already on today for the
//  same lesson and children, made on another device, is reused rather than
//  doubled.
//

import CoreData
import Foundation
import OSLog

@MainActor
struct UpNextWriter {
    let context: NSManagedObjectContext
    var ledger: UpNextLedger = .synced
    var calendar: Calendar = AppCalendar.shared

    private static let logger = Logger(subsystem: "CosmicDaybook", category: "UpNext")

    /// Whether today's picks still need writing.
    func needsWrite(_ loaded: UpNextLoader.Loaded) -> Bool {
        loaded.isSchoolDay && !loaded.input.todayWritten
    }

    /// Writes today's new picks and marks the day written. Returns the plans
    /// it made or moved; nil when the save failed (nothing is marked then).
    @discardableResult
    func writeToday(_ result: UpNextResult, loaded: UpNextLoader.Loaded) -> [String]? {
        guard needsWrite(loaded) else { return [] }
        let today = loaded.input.today
        let notGiven = ledger.notGivenPlans.union(ledger.returnedPlans)
        var written: [String] = []
        var touched: [CDLessonAssignment] = []
        for pick in result.today.picks where pick.planID == nil && !pick.isGiven {
            guard let lessonUUID = UUID(uuidString: pick.lessonID) else { continue }
            let students = pick.children.compactMap(UUID.init(uuidString:))
            guard students.count == pick.children.count, !students.isEmpty else { continue }
            let assignment = existingPlan(
                lessonID: pick.lessonID, children: Set(students), today: today, notGiven: notGiven
            )
                ?? PresentationFactory.makeDraft(lessonID: lessonUUID, studentIDs: students, context: context)
            let period: DayPeriod = pick.half == .morning ? .morning : .afternoon
            if assignment.scheduledFor.map({ calendar.isDate($0, inSameDayAs: today) }) != true {
                assignment.schedule(
                    for: DayHalfPlanner.slot(DayHalfPlanner.lastSlotRank, in: period, on: today, using: calendar),
                    using: calendar
                )
            }
            YearPlanPromotionService.promoteMatchingEntries(into: assignment, scheduledFor: today, context: context)
            if let id = assignment.id?.uuidString {
                written.append(id)
                if ledger.returnedPlans.contains(id) { ledger.setReturned(false, planID: id) }
            }
            touched.append(assignment)
        }
        if !touched.isEmpty { PracticeCheckInTiming.followPlannedLessons(touched, in: context) }
        guard touched.isEmpty || context.safeSave() else {
            Self.logger.error("Up next: today's picks could not be saved")
            return nil
        }
        ledger.recordHolds(result.today.held, postponed: result.today.postponed, on: today)
        ledger.setWritten(written, on: today)
        return written
    }

    /// An open plan for this lesson and exactly these children that is
    /// already on today (made on another device), one from an earlier day
    /// Danny said was not given, or one Up next itself sent back to the
    /// Inbox when a child wasn't ready (never a draft Danny made).
    private func existingPlan(
        lessonID: String, children: Set<UUID>, today: Date, notGiven: Set<String>
    ) -> CDLessonAssignment? {
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(format: "lessonID == %@", lessonID)
        return context.safeFetch(request)
            .filter { !$0.isDeleted && !$0.isPresented && Set($0.resolvedStudentIDs) == children }
            .first { plan in
                guard let when = plan.scheduledFor else {
                    return plan.state == .draft && plan.id.map { notGiven.contains($0.uuidString) } == true
                }
                if calendar.isDate(when, inSameDayAs: today) { return true }
                return when < today && plan.id.map { notGiven.contains($0.uuidString) } == true
            }
    }
}
