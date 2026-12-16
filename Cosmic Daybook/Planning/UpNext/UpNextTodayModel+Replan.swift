//
//  UpNextTodayModel+Replan.swift
//  Cosmic Daybook
//
//  "Today" in How it plans' When should this start? (plan "Up next rules in
//  Settings", step 5): the rest of today is planned again with the new
//  settings. Only the Mac writes picks, so another device leaves a request
//  the Mac's next look acts on, as a top-up does.
//
//  What goes: the plans this morning's write made that are still open, not
//  started, not yet due (`stillAhead`) and carry nothing to lose (no notes,
//  no marks;
//  `PresentationDeletion.summary`). Danny's own plans, given lessons and
//  started ones stay. Then the day is unmarked as written, so the next
//  refresh writes it again from the settings now in force.
//

import CoreData
import Foundation

extension UpNextLedger {

    private static func replanKey(_ day: Date) -> String { keyPrefix + "replan." + dayString(day) }

    /// Asks the Mac to plan the rest of `day` again.
    func requestReplan(on day: Date) { write(Self.replanKey(day), ["1"]) }

    func replanRequested(on day: Date) -> Bool { !read(Self.replanKey(day)).isEmpty }

    /// Forgets that `day` was written (and any replan asked for it).
    func clearWritten(on day: Date) {
        write(Self.writtenKeyPrefix + Self.dayString(day), nil)
        write(Self.replanKey(day), nil)
    }
}

extension UpNextTodayModel {

    /// Takes off today's untouched picks so the next refresh writes the rest
    /// of the day again; on a device that doesn't write, asks the Mac to.
    /// Returns how many picks came off.
    @discardableResult
    func replanRestOfToday(context: NSManagedObjectContext, now: Date = Date()) -> Int {
        let today = calendar.startOfDay(for: now)
        let ledger = ledger.withRecords(in: context)
        guard writesPicks else {
            ledger.requestReplan(on: today)
            if context.hasChanges { _ = context.safeSave() }
            return 0
        }
        let written = ledger.written(on: today) ?? []
        let started = ledger.started
        let parts = calendar.dateComponents([.hour, .minute], from: now)
        let nowMinute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        let cleanUp = ledger.dayTimes(on: today).cleanUp
        // The school day is over: nothing is left of it to plan again.
        guard nowMinute < cleanUp else { return 0 }
        var removed = 0
        for id in written {
            guard let uuid = UUID(uuidString: id) else { continue }
            let request = CDFetchRequest(CDLessonAssignment.self)
            request.predicate = NSPredicate(format: "id == %@", uuid as CVarArg)
            for plan in context.safeFetch(request) where !plan.isDeleted && !plan.isPresented
                && started[id.uppercased()] == nil && started[id] == nil
                && plan.scheduledFor.map({ calendar.isDate($0, inSameDayAs: today) }) == true
                && Self.stillAhead(plan.scheduledFor, nowMinute: nowMinute, cleanUp: cleanUp, calendar: calendar)
                && !PresentationDeletion.summary(of: plan, in: context).needsConfirmation {
                PresentationDeletion.delete(plan, in: context)
                removed += 1
            }
        }
        ledger.clearWritten(on: today)
        if context.hasChanges { _ = context.safeSave() }
        refresh(context: context, now: now)
        return removed
    }

    /// Whether a plan on today is still to come at `nowMinute`, so planning
    /// again may take it off: nothing once clean-up has passed, no morning
    /// lesson once the morning is over, and no set time already reached. A
    /// lesson whose time has gone may have been given and not yet answered,
    /// and must reach "Before you go" (bug hunt 2026-12-15: a 1 PM "Today"
    /// deleted the morning's lessons).
    nonisolated static func stillAhead(
        _ scheduledFor: Date?, nowMinute: Int, cleanUp: Int, calendar: Calendar
    ) -> Bool {
        guard let scheduledFor, nowMinute < cleanUp else { return false }
        if let set = DayHalfPlanner.setMinute(of: scheduledFor, using: calendar) { return set > nowMinute }
        switch DayHalfPlanner.moment(of: scheduledFor, using: calendar) {
        case .half(.morning): return nowMinute < 12 * 60
        default: return true
        }
    }
}
