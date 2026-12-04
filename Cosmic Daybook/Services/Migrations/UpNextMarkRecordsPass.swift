//
//  UpNextMarkRecordsPass.swift
//  Cosmic Daybook
//
//  The one-time launch pass of schema 27 (plan "Lessons essentials", step
//  8) that copies Up next's marks from iCloud key-value storage into
//  records (`CDUpNextMark`): the children's Not ready marks, the holds, the
//  moves, the plans answered Not given, what each target counts as and the
//  plans each morning's write made.
//
//  It reads key-value storage through `Seeds`, captured on the main actor
//  before the background launch pass, and never writes or deletes a key:
//  older builds keep reading them. An entry that has a record already, live
//  or cleared, is left alone, so running it twice, or on two Macs before
//  they sync, changes nothing more; the copies two Macs make share an id
//  (`UpNextMarkStore.stableID`) and the dedup folds them. A copy is never
//  stamped, so whatever Danny does on any device wins over it. It deletes
//  nothing.
//

import CoreData
import Foundation
import OSLog

nonisolated enum UpNextMarkRecordsPass {
    private static let logger = Logger.migration

    /// What the pass reads from iCloud key-value storage: each ledger key
    /// whose marks are kept as records, with its entries.
    nonisolated struct Seeds: Sendable, Equatable {
        var entries: [String: [String]] = [:]
    }

    // MARK: - Running

    /// Makes a record for every seeded entry that has none. Never saves.
    /// Returns how many it made.
    @discardableResult
    static func run(using context: NSManagedObjectContext, seeds: Seeds, now: Date = Date()) -> Int {
        var known = Set<String>()
        for record in UpNextMarkStore.allRecords(in: context) {
            known.insert(record.key + "\n" + record.entry)
        }
        var made = 0
        for (key, entries) in seeds.entries.sorted(by: { $0.key < $1.key }) where UpNextLedger.keepsRecords(key) {
            for entry in entries where known.insert(key + "\n" + entry).inserted {
                let mark = CDUpNextMark(context: context)
                mark.id = UpNextMarkStore.stableID(key: key, entry: entry)
                mark.key = key
                mark.entry = entry
                mark.createdAt = now
                // Unstamped: anything Danny does wins over this copy.
                mark.modifiedAt = nil
                made += 1
            }
        }
        return made
    }

    /// `run`, then a save, once per device outside the first download from
    /// iCloud and while nothing else is unsaved. The done flag
    /// (`UserDefaultsKeys.upNextMarkRecordsDone`) is set only after the
    /// save; a restore and Re-download clear it, so the pass looks again.
    /// Returns how many it made, or nil when it didn't run or couldn't save.
    @discardableResult
    static func runIfDue(
        using context: NSManagedObjectContext,
        seeds: Seeds?,
        firstDownloadPending: Bool,
        defaults: UserDefaults = .standard
    ) -> Int? {
        guard let seeds, isDue(firstDownloadPending: firstDownloadPending, defaults: defaults),
              !context.hasChanges else { return nil }
        let made = run(using: context, seeds: seeds)
        guard !context.hasChanges || context.safeSave() else {
            context.rollback()
            return nil
        }
        defaults.set(true, forKey: UserDefaultsKeys.upNextMarkRecordsDone)
        if made > 0 {
            logger.notice("Up next marks: \(made, privacy: .public) copied from iCloud key-value storage into records")
        }
        return made
    }

    static func isDue(firstDownloadPending: Bool, defaults: UserDefaults = .standard) -> Bool {
        !firstDownloadPending && !defaults.bool(forKey: UserDefaultsKeys.upNextMarkRecordsDone)
    }
}

extension UpNextMarkRecordsPass.Seeds {
    /// What iCloud key-value storage holds now under the keys kept as records.
    @MainActor
    static func current(store: SyncedPreferencesStore = .shared) -> Self {
        var seeds = Self()
        for key in store.storedKeys(withPrefix: UpNextLedger.keyPrefix) where UpNextLedger.keepsRecords(key) {
            let entries = store.get(key: key) as? [String] ?? []
            if !entries.isEmpty { seeds.entries[key] = entries }
        }
        return seeds
    }
}
