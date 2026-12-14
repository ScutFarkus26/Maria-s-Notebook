//
//  UpNextMarkStore.swift
//  Cosmic Daybook
//
//  Up next's marks as records (`CDUpNextMark`, schema 27; plan "Lessons
//  essentials", step 8): the children's Not ready marks, the holds and
//  moves, the plans answered Not given, what a target counts as and the
//  plans each morning's write made. Until then they lived only in iCloud
//  key-value storage, which `UpNextLedger` still writes so an older build
//  sees the same, and which is still read for an entry with no record here.
//
//  One record per entry under a ledger key. A cleared entry keeps its record
//  with `removedAt` set, so a copy elsewhere can't bring it back. The record
//  with the newest `modifiedAt` decides an entry; at a tie, a removal wins;
//  one never stamped (the launch pass's copy) is the oldest.
//
//  Nothing here saves; the caller saves with the rest of its change. Every
//  function runs on its context's queue.
//

import CoreData
import Foundation

nonisolated enum UpNextMarkStore {

    /// The id the record of `entry` under `key` takes, the same on every device.
    static func stableID(key: String, entry: String) -> UUID {
        UUID(stableFrom: "upNextMark|\(key)|\(entry)")
    }

    /// When a record was written, to the whole millisecond as CloudKit keeps
    /// it (`DataCleanupService.millisecondKey`); one never stamped is the oldest.
    static func stampKey(_ mark: CDUpNextMark) -> Int64 {
        DataCleanupService.millisecondKey(mark.modifiedAt) ?? .min
    }

    /// Whether `lhs` decides its entry over `rhs`: newer, or as new and a removal.
    static func wins(_ lhs: CDUpNextMark, over rhs: CDUpNextMark) -> Bool {
        let (left, right) = (stampKey(lhs), stampKey(rhs))
        if left != right { return left > right }
        return lhs.removedAt != nil && rhs.removedAt == nil
    }

    // MARK: - Reading

    /// The records under `key`, none deleted.
    static func records(key: String, in context: NSManagedObjectContext) -> [CDUpNextMark] {
        let request = CDFetchRequest(CDUpNextMark.self)
        request.predicate = NSPredicate(format: "key == %@", key)
        return context.safeFetch(request).filter { !$0.isDeleted }
    }

    /// Every record, none deleted.
    static func allRecords(in context: NSManagedObjectContext) -> [CDUpNextMark] {
        context.safeFetch(CDFetchRequest(CDUpNextMark.self)).filter { !$0.isDeleted }
    }

    /// Each entry's deciding record.
    static func deciding(_ records: [CDUpNextMark]) -> [String: CDUpNextMark] {
        var result: [String: CDUpNextMark] = [:]
        for record in records {
            if let current = result[record.entry], !wins(record, over: current) { continue }
            result[record.entry] = record
        }
        return result
    }

    /// The entries under `key`: `stored` (what key-value storage holds) less
    /// those a record cleared, then the records' own, oldest first.
    static func entries(key: String, stored: [String], in context: NSManagedObjectContext) -> [String] {
        let decided = deciding(records(key: key, in: context))
        var result: [String] = []
        var seen = Set<String>()
        for entry in stored where decided[entry]?.removedAt == nil && seen.insert(entry).inserted {
            result.append(entry)
        }
        let live = decided.values.filter { $0.removedAt == nil && !seen.contains($0.entry) }
        for record in live.sorted(by: precedes) {
            result.append(record.entry)
        }
        return result
    }

    private static func precedes(_ lhs: CDUpNextMark, _ rhs: CDUpNextMark) -> Bool {
        let (left, right) = (lhs.createdAt ?? .distantPast, rhs.createdAt ?? .distantPast)
        if left != right { return left < right }
        return lhs.entry < rhs.entry
    }

    // MARK: - Writing

    /// Makes the entries under `key` read `wanted`, where `current` is what
    /// they read before (`entries`). An entry wanted gets a live record
    /// stamped `now` unless it has one; one no longer wanted is cleared
    /// (`removedAt`), its record made if it had none. Returns whether
    /// anything changed.
    @discardableResult
    static func set(
        key: String, from current: [String], to wanted: [String],
        in context: NSManagedObjectContext, now: Date = Date()
    ) -> Bool {
        let decided = deciding(records(key: key, in: context))
        let want = Set(wanted)
        var changed = false
        for entry in want {
            if let record = decided[entry], record.removedAt == nil { continue }
            stamp(entry, key: key, removed: false, record: decided[entry], in: context, now: now)
            changed = true
        }
        let live = Set(current).union(decided.values.filter { $0.removedAt == nil }.map(\.entry))
        for entry in live where !want.contains(entry) {
            stamp(entry, key: key, removed: true, record: decided[entry], in: context, now: now)
            changed = true
        }
        return changed
    }

    /// After `set` put `new` in where `old` was (an entry rewritten in
    /// place), gives `new`'s record the earliest creation time of `old`'s
    /// records, so it keeps its place in the order `entries` reads records
    /// in. Returns whether it changed one.
    @discardableResult
    static func keepPlace(key: String, of old: String, for new: String, in context: NSManagedObjectContext) -> Bool {
        let all = records(key: key, in: context)
        guard let created = all.filter({ $0.entry == old }).compactMap(\.createdAt).min(),
              let record = deciding(all.filter { $0.entry == new })[new], record.removedAt == nil,
              record.createdAt.map({ $0 > created }) ?? true else { return false }
        record.createdAt = created
        return true
    }

    private static func stamp(
        _ entry: String, key: String, removed: Bool, record: CDUpNextMark?,
        in context: NSManagedObjectContext, now: Date
    ) {
        let mark = record ?? CDUpNextMark(context: context)
        if record == nil {
            mark.id = stableID(key: key, entry: entry)
            mark.key = key
            mark.entry = entry
            mark.createdAt = now
        }
        mark.removedAt = removed ? now : nil
        mark.modifiedAt = now
    }
}
