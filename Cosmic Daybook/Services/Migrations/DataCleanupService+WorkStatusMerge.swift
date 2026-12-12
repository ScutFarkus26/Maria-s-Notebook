//
//  DataCleanupService+WorkStatusMerge.swift
//  Cosmic Daybook
//
//  Launch-time fold of the retired completion outcome into `WorkStatus`
//  (2026-09-15). Until 2026-12-11 it ran every launch, for a device that had
//  not updated yet or a first download still arriving. Every device has long
//  since updated, so it now runs once per device outside the first download,
//  and again after each restore, since an older backup's outcome restores as
//  it is (`MigrationRunner.legacyPassesDue`).
//
//  Since 2026-10-05 the outcome is cleared once folded, and wherever an
//  earlier build left it. Left in place, it folded again: a row folded to
//  Mastered, reopened and closed as plain Done read as `complete` +
//  `proficient` once more, and the next launch made it Mastered on every
//  device. The folded status is the record of what was there.
//

import CoreData
import Foundation
import OSLog

nonisolated extension DataCleanupService {

    /// Rewrites `statusRaw` on every row that still carries the old
    /// `complete` + outcome pair, per `WorkStatusMigration.merged`, and clears
    /// `completionOutcomeRaw` on every row that has one. Returns how many rows
    /// changed. Never saves.
    @discardableResult
    static func mergeWorkCompletionOutcomes(using context: NSManagedObjectContext) -> Int {
        let request = CDFetchRequest(CDWorkModel.self)
        request.predicate = NSPredicate(format: "completionOutcomeRaw != nil")
        var changed = 0
        for work in context.safeFetch(request) where !work.isDeleted {
            let merged = WorkStatusMigration.merged(statusRaw: work.statusRaw, outcomeRaw: work.completionOutcomeRaw)
            if merged != work.statusRaw {
                work.statusRaw = merged
            }
            work.completionOutcomeRaw = nil
            changed += 1
        }
        if changed > 0 {
            logger.info("Work status merge: folded and cleared \(changed, privacy: .public) retired outcome(s)")
        }
        return changed
    }
}
