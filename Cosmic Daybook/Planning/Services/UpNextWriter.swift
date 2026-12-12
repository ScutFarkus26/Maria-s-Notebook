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
//  children (made on another device), one of its own it sent back to the
//  Inbox when a child wasn't ready, and the Inbox plans that mark the lesson
//  ready for the children it picked: those come onto today's plan (the
//  Inbox plan itself when it holds only picked children), so the lesson
//  isn't left waiting in the Inbox as well.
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
    /// `fits` says which picks fit before clean-up (the running list's timing,
    /// `UpNextTodayModel.fittingToday`): time is the day's only limit (Danny,
    /// 2026-12-11), so a pick that doesn't fit isn't written, and it comes up
    /// again on the next school day.
    @discardableResult
    func writeToday(
        _ result: UpNextResult, loaded: UpNextLoader.Loaded, fits: (UpNextPick) -> Bool = { _ in true }
    ) -> [String]? {
        guard needsWrite(loaded) else { return [] }
        let today = loaded.input.today
        let returned = ledger.returnedPlans
        var written: [String] = []
        var touched: [CDLessonAssignment] = []
        var groups: [String: [String]] = [:]
        for pick in result.today.picks where pick.planID == nil && !pick.isGiven && fits(pick) {
            guard let lessonUUID = UUID(uuidString: pick.lessonID) else { continue }
            let students = pick.children.compactMap(UUID.init(uuidString:))
            guard students.count == pick.children.count, !students.isEmpty else { continue }
            let assignment = existingPlan(
                lessonID: pick.lessonID, children: Set(students), today: today, returned: returned
            )
                ?? fromInbox(lessonID: lessonUUID, children: students)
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
                groups[id] = assignment.resolvedStudentIDs.map(\.uuidString)
                if ledger.returnedPlans.contains(id) { ledger.setReturned(false, planID: id) }
            }
            touched.append(assignment)
        }
        if !touched.isEmpty { PracticeCheckInTiming.followPlannedLessons(touched, in: context) }
        guard touched.isEmpty || context.safeSave() else {
            Self.logger.error("Up next: today's picks could not be saved")
            return nil
        }
        // The marks only once the picks are saved; as records, they save too.
        let marks = ledger.withRecords(in: context)
        marks.recordHolds(result.today.held, postponed: result.today.postponed, on: today)
        marks.setWritten(written, on: today)
        marks.recordWrittenGroups(groups, on: today)
        if context.hasChanges, !context.safeSave() {
            Self.logger.error("Up next: today's marks could not be saved as records")
        }
        return written
    }

    /// Today's plan for the lesson built from the Inbox plans marking it
    /// ready for these children; nil when none of them has one. An Inbox plan
    /// holding only picked children becomes today's plan; the other picked
    /// children are moved onto it from theirs (`PresentationGroupMove`, so
    /// their notes and year-plan entries follow), and anyone left on an Inbox
    /// plan stays ready there.
    private func fromInbox(lessonID: UUID, children: [UUID]) -> CDLessonAssignment? {
        let picked = Set(children.map(\.uuidString))
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(format: "lessonID == %@ AND scheduledFor == nil", lessonID.uuidString)
        let inbox = context.safeFetch(request)
            .filter { !$0.isDeleted && !$0.isGiven && !$0.studentIDs.filter(picked.contains).isEmpty }
            .sorted { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }
        guard !inbox.isEmpty else { return nil }
        let target = inbox
            .filter { Set($0.studentIDs).isSubset(of: picked) }
            .max { $0.studentIDs.count < $1.studentIDs.count }
            ?? PresentationFactory.makeDraft(lessonID: lessonID, studentIDs: [], context: context)
        for child in children where !target.studentIDs.contains(child.uuidString) {
            if let source = inbox.first(where: { $0 !== target && $0.studentIDs.contains(child.uuidString) }) {
                _ = PresentationGroupMove.move(child, from: source, to: target, in: context)
            } else {
                target.studentIDs.append(child.uuidString)
                target.updateDenormalizedKeys()
            }
        }
        return target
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
