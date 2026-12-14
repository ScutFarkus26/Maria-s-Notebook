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
        Set([
            heldKey, postponedKey, notGivenKey, countsAsKey, presentAgainKey, pairsKey, wroteGroupsKey, swapsKey,
            exceptionsKey
        ])
        .union(runningListKeys).union(recordsOnlyKeys)
    }
    nonisolated static var recordKeyPrefixes: [String] {
        [notReadyKeyPrefix, writtenKeyPrefix] + recordsOnlyKeyPrefixes
    }

    /// The keys kept as records alone, never in key-value storage (plan
    /// "Giving a lesson"): no older build reads them, and a record is taken
    /// back by the recorder's Undo where a key-value copy would not be.
    nonisolated static var recordsOnlyKeyPrefixes: [String] { [shakyKeyPrefix, notReadyWhyKeyPrefix] }

    /// Whole keys kept as records alone (plan "Up next in three layers"):
    /// the assistant's suggestions, ideas and proposals, which no older build
    /// may read, so a suggestion never plans a day there.
    nonisolated static var recordsOnlyKeys: Set<String> { [suggestedExceptionsKey, ideasKey, proposalsKey] }

    nonisolated static func keepsRecordsOnly(_ key: String) -> Bool {
        recordsOnlyKeys.contains(key) || recordsOnlyKeyPrefixes.contains { key.hasPrefix($0) && key.count > $0.count }
    }

    /// Whether the marks under `key` are kept as records.
    nonisolated static func keepsRecords(_ key: String) -> Bool {
        recordKeys.contains(key) || recordKeyPrefixes.contains { key.hasPrefix($0) && key.count > $0.count }
    }

    /// Takes `entries` out of `key` in key-value storage alone (the
    /// recorder's Undo, for the copy a record's undo doesn't reach). Does
    /// nothing on a ledger that already keeps its marks as records.
    func removeStored(_ entries: [String], key: String) {
        guard !marksInRecords, !entries.isEmpty else { return }
        let current = read(key)
        let drop = Set(entries)
        let kept = current.filter { !drop.contains($0) }
        if kept != current { write(key, kept.isEmpty ? nil : kept) }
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
                let stored = Self.keepsRecordsOnly(key) ? [] : storedRead(key)
                return UpNextMarkStore.entries(key: key, stored: stored, in: context)
            },
            write: { key, value in
                guard Self.keepsRecords(key) else { return storedWrite(key, value) }
                let recordsOnly = Self.keepsRecordsOnly(key)
                let current = UpNextMarkStore.entries(
                    key: key, stored: recordsOnly ? [] : storedRead(key), in: context
                )
                if !recordsOnly { storedWrite(key, value) }
                UpNextMarkStore.set(key: key, from: current, to: value ?? [], in: context)
                // A key-value write announces itself (`synced`); a records-only
                // one (a suggestion, an idea, a proposal) must too, so a page
                // that shows them reads them again.
                if recordsOnly { NotificationCenter.default.post(name: Self.didWrite, object: nil) }
            },
            picks: ledger.picks,
            marksInRecords: true,
            isSampleClass: ledger.isSampleClass,
            addOnStore: ledger.addOnStore
        )
        return ledger
    }
}
