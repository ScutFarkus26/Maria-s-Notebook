//
//  UpNextLedger+MarkRecords.swift
//  Cosmic Daybook
//
//  Where the ledger keeps its marks as records (schema 27; plan "Lessons
//  essentials", step 8): the keys below are read from and written to
//  `CDUpNextMark` through `UpNextMarkStore`, and still to iCloud key-value
//  storage too, so an older build sees the same. Every reader of the ledger
//  (Up next, the library census, a lesson merge) reads them as before.
//
//  The rest stays in key-value storage alone: each day's Not today children
//  and top-up request, the plans sent back to the Inbox, and resting
//  subjects. The strand picks have records of their own (schema 26), and
//  Not a lesson became the lesson's `isTeacherNote`.
//

import CoreData
import Foundation

extension UpNextLedger {

    /// The keys kept as records, and the prefixes of the per-child and
    /// per-day ones.
    nonisolated static var recordKeys: Set<String> {
        Set([heldKey, postponedKey, notGivenKey, countsAsKey, presentAgainKey, pairsKey, wroteGroupsKey, swapsKey]).union(runningListKeys)
    }
    nonisolated static var recordKeyPrefixes: [String] { [notReadyKeyPrefix, writtenKeyPrefix] }

    /// Whether the marks under `key` are kept as records.
    nonisolated static func keepsRecords(_ key: String) -> Bool {
        recordKeys.contains(key) || recordKeyPrefixes.contains { key.hasPrefix($0) && key.count > $0.count }
    }

    /// This ledger with its strand picks and its marks kept as records in
    /// `context` too. The caller saves what it writes.
    func withRecords(in context: NSManagedObjectContext) -> UpNextLedger {
        var ledger = withPickRecords(in: context)
        guard !ledger.marksInRecords else { return ledger }
        let (storedRead, storedWrite) = (ledger.read, ledger.write)
        ledger = UpNextLedger(
            read: { key in
                guard Self.keepsRecords(key) else { return storedRead(key) }
                return UpNextMarkStore.entries(key: key, stored: storedRead(key), in: context)
            },
            write: { key, value in
                guard Self.keepsRecords(key) else { return storedWrite(key, value) }
                let current = UpNextMarkStore.entries(key: key, stored: storedRead(key), in: context)
                storedWrite(key, value)
                UpNextMarkStore.set(key: key, from: current, to: value ?? [], in: context)
            },
            picks: ledger.picks,
            marksInRecords: true,
            isSampleClass: ledger.isSampleClass
        )
        return ledger
    }
}
