//
//  UpNextTodayModel+Upkeep.swift
//  Cosmic Daybook
//
//  What the device that adds Up next's picks (the Mac) does before a redraw
//  (plan "Up next in three layers", step 5): the special cases' daily pass
//  (`UpNextExceptionEnds`), and the How it plans settings saved again once
//  for older builds (`UpNextSettingsStore.saveAgainForOlderBuilds`). Only
//  there: two devices ending the same case would each write a copy of their
//  own, and a read-only look (Ready for tomorrow, a child's page, Claude's
//  running list) writes nothing. Neither runs while the first download from
//  iCloud is under way.
//

import CoreData
import Foundation

extension UpNextTodayModel {

    /// The upkeep, with `now` as it really is. The pass waits while the
    /// context holds an edit not yet saved, so its save carries nothing but
    /// its own change; the next redraw runs it.
    func keepUp(context: NSManagedObjectContext, now: Date) {
        guard writesPicks else { return }
        let pending = firstDownloadPending()
        if !context.hasChanges, UpNextExceptionEnds.run(
            ledger: ledger, context: context, today: now, calendar: calendar, input: lineForPass(on: now),
            firstDownloadPending: pending
        ) {
            // Its own save marked the line changed; the redraw that follows reads it.
            _ = changes?.consume(pendingIn: context)
        }
        // My Class's settings only, and never from a test run's store.
        guard !pending, !ledger.isSampleClass, !AppBootstrapping.isRunningUnitTests else { return }
        UpNextSettingsStore.saveAgainForOlderBuildsOnce(now: now)
    }

    /// The line as last loaded, when it was loaded for `now`'s day: what
    /// "caught up" and "practice caught up" read, so the pass needn't load it again.
    private func lineForPass(on now: Date) -> UpNextInput? {
        guard let input = loaded?.input, calendar.isDate(input.today, inSameDayAs: now) else { return nil }
        return input
    }
}
