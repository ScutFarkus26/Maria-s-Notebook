//
//  UpNextWriter.swift
//  Cosmic Daybook
//
//  Puts today's Up next picks on the calendar, once each school day, as
//  ordinary planned presentations, so the record, the Daybook Assistant and
//  the 3:45 check read them like any other plan. The rest of the week is
//  never written.
//
//  Only the Mac writes (Danny, 2026-11-30): two devices opening Today before
//  iCloud caught up would each add the same picks. iPhone and iPad show the
//  line and save his answers; the Mac's next look acts on them.
//
//  It only ever adds. It never closes, discards, records or moves a plan
//  someone else made: a plan Danny answered "not given" stays on its day. The
//  only plans it reuses are one already on today for the same lesson and
//  children (made on another device) and one of its own it sent back to the
//  Inbox when a child wasn't ready.
//

import CoreData
import Foundation
import OSLog

@MainActor
struct UpNextWriter {
    let context: NSManagedObjectContext
    var ledger: UpNextLedger = .synced
    var calendar: Calendar = AppCalendar.shared

    /// Whether this device adds picks to the calendar: the Mac only.
    var writesPicks: Bool = UpNextWriter.writesOnThisDevice

    private static let logger = Logger(subsystem: "CosmicDaybook", category: "UpNext")

    /// Only the Mac adds Up next's picks.
    nonisolated static var writesOnThisDevice: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }

    /// Whether today's picks still need writing on this device.
    func needsWrite(_ loaded: UpNextLoader.Loaded) -> Bool {
        writesPicks && loaded.isSchoolDay && !loaded.input.todayWritten
    }

    /// Writes today's new picks and marks the day written. Returns the plans
    /// it made or moved; nil when the save failed (nothing is marked then).
    @discardableResult
    func writeToday(_ result: UpNextResult, loaded: UpNextLoader.Loaded) -> [String]? {
        guard needsWrite(loaded) else { return [] }
        let today = loaded.input.today
        let returned = ledger.returnedPlans
        var written: [String] = []
        var touched: [CDLessonAssignment] = []
        for pick in result.today.picks where pick.planID == nil && !pick.isGiven {
            guard let lessonUUID = UUID(uuidString: pick.lessonID) else { continue }
            let students = pick.children.compactMap(UUID.init(uuidString:))
            guard students.count == pick.children.count, !students.isEmpty else { continue }
            let assignment = existingPlan(
                lessonID: pick.lessonID, children: Set(students), today: today, returned: returned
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
    /// already on today (made on another device), or one Up next itself sent
    /// back to the Inbox when a child wasn't ready (never a draft Danny made).
    private func existingPlan(
        lessonID: String, children: Set<UUID>, today: Date, returned: Set<String>
    ) -> CDLessonAssignment? {
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(format: "lessonID == %@", lessonID)
        return context.safeFetch(request)
            .filter { !$0.isDeleted && !$0.isPresented && Set($0.resolvedStudentIDs) == children }
            .first { plan in
                guard let when = plan.scheduledFor else {
                    return plan.state == .draft && plan.id.map { returned.contains($0.uuidString) } == true
                }
                return calendar.isDate(when, inSameDayAs: today)
            }
    }
}
