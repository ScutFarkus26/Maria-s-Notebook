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
//  started and carry nothing to lose (no notes, no marks;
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
        var removed = 0
        for id in written {
            guard let uuid = UUID(uuidString: id) else { continue }
            let request = CDFetchRequest(CDLessonAssignment.self)
            request.predicate = NSPredicate(format: "id == %@", uuid as CVarArg)
            for plan in context.safeFetch(request) where !plan.isDeleted && !plan.isPresented
                && started[id.uppercased()] == nil && started[id] == nil
                && plan.scheduledFor.map({ calendar.isDate($0, inSameDayAs: today) }) == true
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
}
