//
//  UpNextExceptionEnds.swift
//  Cosmic Daybook
//
//  The daily pass over the special cases (plan "Up next in three layers",
//  step 5). The device that adds Up next's picks (the Mac) runs it before a
//  redraw (`UpNextTodayModel.keepUp`); never the planner, a view or a
//  read-only look, and never while the first download from iCloud is under
//  way, when a goal could look met, or not, on half the notebook.
//  - Copies of one case that two devices each rewrote are put back to one
//    (`UpNextLedger.winningCopies`).
//  - One whose own end (`endsWhen`) the notebook shows met ends: `endedOn`
//    is the day the data shows it (never before the day it was added, never
//    after today; the day before today when only now is known),
//    `endedReason` a fixed sentence ("Ruth caught up Jan 6"), and
//    `endSeenOn` today, from which Turn back on stays 30 days.
//  - Ones ended more than 30 days ago are let go (`letGoOfOldExceptions`),
//    never one this pass ended.
//  Nothing else is written: an entry saved before this build keeps its
//  text (its check-in counts from `clockStartWithoutDates`), since stamping
//  it with each device's own day made two live copies of it. A rewritten
//  entry keeps its record's place (`UpNextMarkStore.keepPlace`). An entry
//  this build can't read whole (a newer build's) is never rewritten or
//  dropped.
//

import CoreData
import Foundation

@MainActor
enum UpNextExceptionEnds {

    /// Runs the pass over `ledger`'s special cases (as records) and saves
    /// `context` when it changed any. `input`, the line as last loaded, is
    /// read for "caught up" and "practice caught up"; without it the pass
    /// loads the line itself when one of those is waiting. Returns whether
    /// anything changed, so the caller can load the line again. Does nothing
    /// while the first download is `firstDownloadPending`.
    @discardableResult
    static func run(
        ledger: UpNextLedger, context: NSManagedObjectContext, today: Date, calendar: Calendar,
        input: UpNextInput? = nil, firstDownloadPending: Bool = FirstDownloadGate.isPending()
    ) -> Bool {
        guard !firstDownloadPending else { return false }
        let ledger = ledger.withRecords(in: context)
        let key = UpNextLedger.exceptionsKey
        let entries = ledger.read(key)
        guard !entries.isEmpty else { return false }
        let pass = Pass(ledger: ledger, context: context, today: today, calendar: calendar, input: input)
        var replaced: [(old: String, new: String)] = []
        let rewritten = keptCopies(entries).map { entry in
            let new = pass.rewrite(entry)
            if new != entry { replaced.append((entry, new)) }
            return new
        }
        if rewritten != entries {
            ledger.write(key, rewritten)
            for (old, new) in replaced { UpNextMarkStore.keepPlace(key: key, of: old, for: new, in: context) }
        }
        ledger.letGoOfOldExceptions(today: pass.today, calendar: calendar)
        let changed = ledger.read(key) != entries
        if changed, context.hasChanges { context.safeSave() }
        return changed
    }

    /// `entries` without the losing copies of a case (`winningCopies`),
    /// except a copy this build can't read whole: a newer build's fields
    /// would go with it.
    nonisolated static func keptCopies(_ entries: [String]) -> [String] {
        let winners = Set(UpNextLedger.winningCopies(entries))
        return entries.filter { entry in
            winners.contains(entry) || UpNextLedger.exception(from: entry).map { !readsWhole(entry, as: $0) } ?? true
        }
    }

    /// "Jan 6": fixed English, the same on every device.
    nonisolated static func shortDay(_ day: Date, calendar: Calendar) -> String {
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        let parts = calendar.dateComponents([.month, .day], from: day)
        let month = parts.month.flatMap { months.indices.contains($0 - 1) ? months[$0 - 1] : nil } ?? ""
        return "\(month) \(parts.day ?? 1)"
    }

    /// Whether this build reads every field `entry` holds, so writing it
    /// back loses nothing a newer build saved in it.
    nonisolated static func readsWhole(_ entry: String, as exception: UpNextException) -> Bool {
        guard let again = UpNextLedger.entry(exception) else { return false }
        func keys(_ text: String) -> Set<String>? {
            ((try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]).map { Set($0.keys) }
        }
        guard let old = keys(entry), let new = keys(again) else { return false }
        return old.isSubset(of: new)
    }
}

// MARK: - One pass

extension UpNextExceptionEnds {

    /// One run's reads, each made once and only when an entry needs it.
    final class Pass {
        let ledger: UpNextLedger
        let context: NSManagedObjectContext
        let today: Date
        let calendar: Calendar
        private(set) var loadedInput: UpNextInput?

        init(ledger: UpNextLedger, context: NSManagedObjectContext, today: Date, calendar: Calendar,
             input: UpNextInput?) {
            self.ledger = ledger
            self.context = context
            self.today = calendar.startOfDay(for: today)
            self.calendar = calendar
            loadedInput = input
        }

        /// The day before today: when the data shows a goal met only now.
        var dayBefore: Date { calendar.date(byAdding: .day, value: -1, to: today) ?? today }

        /// The line, loaded the first time it is needed.
        var input: UpNextInput {
            if let loadedInput { return loadedInput }
            let loaded = UpNextLoader(context: context, ledger: ledger, calendar: calendar).load(today: today).input
            loadedInput = loaded
            return loaded
        }

        lazy var index = SharedRecordReads.recordIndex(in: self.context)

        /// Upper-cased student id → her name as the special cases page shows it ("Maya S").
        lazy var names: [String: String] = {
            var names: [String: String] = [:]
            for student in DataQueryService(context: self.context).fetchAllStudents(excludeWithdrawn: false) {
                guard let id = student.id?.uuidString.uppercased(), names[id] == nil else { continue }
                names[id] = student.shortName
            }
            return names
        }()

        /// The entry as it should read after today's pass: unchanged unless
        /// it met its own end.
        func rewrite(_ entry: String) -> String {
            guard let exception = UpNextLedger.exception(from: entry), exception.endedOn == nil,
                  !exception.hasEnded(before: today, calendar: calendar),
                  UpNextExceptionEnds.readsWhole(entry, as: exception), let end = end(of: exception)
            else { return entry }
            var updated = exception
            updated.endedOn = UpNextLedger.dayString(end.last, calendar: calendar)
            updated.endedReason = end.reason
            updated.endSeenOn = UpNextLedger.dayString(today, calendar: calendar)
            return UpNextLedger.entry(updated) ?? entry
        }

        /// The first day the case counts data from: the day it was added (or
        /// last kept; `clockStartWithoutDates` with neither, the same on
        /// every device), or its own first day when later.
        func since(_ exception: UpNextException) -> Date {
            let added = exception.addedAt.map { calendar.startOfDay(for: $0) }
                ?? exception.keptOn.flatMap { UpNextLedger.day(from: $0, calendar: calendar) }
                ?? UpNextLedger.day(from: UpNextException.clockStartWithoutDates, calendar: calendar)
                ?? today
            let first = exception.span == .untilDate
                ? exception.from.flatMap { UpNextLedger.day(from: $0, calendar: calendar) } : nil
            return max(added, first ?? .distantPast)
        }
    }

    struct End: Equatable {
        /// The last day the case holds.
        let last: Date
        /// "Ruth caught up Jan 6".
        let reason: String
    }
}
