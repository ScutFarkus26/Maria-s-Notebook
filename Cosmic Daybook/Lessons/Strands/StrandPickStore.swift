//
//  StrandPickStore.swift
//  Cosmic Daybook
//
//  Each child's current Up next strands as records (`CDStrandPick`, schema
//  26; plan "Library essentials", Step 3). Until then they lived only in
//  iCloud key-value storage (`UpNext.strands.<child>`), which is still read
//  for a child and subject with no record here, and still written so an
//  older build sees the same pick. Danny's picks go through
//  `UpNextLedger.setStrands`, which writes here.
//
//  A child keeps one set of picks in a subject: every write stamps its whole
//  set (`set`), readers take the set written last (`currentSet`), and the
//  duplicate cleanup and every restore delete older sets (`keepCurrentSets`).
//
//  Nothing here saves; the caller saves with the rest of its change. Every
//  function runs on its context's queue.
//

import CoreData
import Foundation
import os

nonisolated enum StrandPickStore {

    /// The id a pick of `strandID` ("" for no strand) for a child in a
    /// subject takes, the same on every device.
    static func stableID(studentID: String, subject: UpNextSubject, strandID: String) -> UUID {
        UUID(stableFrom: "strandPick|\(studentID.uppercased())|\(subject.rawValue)|\(strandID.uppercased())")
    }

    /// Every pick record, by child (upper-cased id) and subject, in order.
    static func allPicks(in context: NSManagedObjectContext) -> [String: [UpNextSubject: [CDStrandPick]]] {
        group(context.safeFetch(CDFetchRequest(CDStrandPick.self)))
    }

    /// The child's pick records by subject, in order; a subject with none is absent.
    static func picks(for studentID: String, in context: NSManagedObjectContext) -> [UpNextSubject: [CDStrandPick]] {
        let request = CDFetchRequest(CDStrandPick.self)
        request.predicate = NSPredicate(format: "studentID ==[c] %@", studentID)
        return group(context.safeFetch(request))[studentID.uppercased()] ?? [:]
    }

    private static func group(_ records: [CDStrandPick]) -> [String: [UpNextSubject: [CDStrandPick]]] {
        var result: [String: [UpNextSubject: [CDStrandPick]]] = [:]
        for record in records where !record.isDeleted {
            guard let subject = record.subject, !record.studentID.isEmpty else { continue }
            result[record.studentID.uppercased(), default: [:]][subject, default: []].append(record)
        }
        for (child, bySubject) in result {
            result[child] = bySubject.mapValues { $0.sorted(by: precedes) }
        }
        return result
    }

    private static func precedes(_ lhs: CDStrandPick, _ rhs: CDStrandPick) -> Bool {
        if lhs.orderIndex != rhs.orderIndex { return lhs.orderIndex < rhs.orderIndex }
        return (lhs.id?.uuidString ?? "") < (rhs.id?.uuidString ?? "")
    }

    /// Sets the child's strands in a subject, by strand id in order; an
    /// empty list is "no strand" chosen. The child's other records in the
    /// subject go. Writes only what changes; returns whether anything did.
    ///
    /// A change stamps every record of the set with `now`, so the whole set
    /// is the newest and wins over one another device wrote before it saw
    /// this one (`currentSet`). The launch pass's copy of an old key-value
    /// pick isn't `stamped`, so any set Danny made wins over it.
    @discardableResult
    static func set(
        strandIDs: [String], subject: UpNextSubject, studentID: String,
        in context: NSManagedObjectContext, now: Date = Date(), stamped: Bool = true
    ) -> Bool {
        let wanted = strandIDs.isEmpty ? [""] : strandIDs
        var existing = picks(for: studentID, in: context)[subject] ?? []
        var written: [CDStrandPick] = []
        var changed = false
        for (place, strandID) in wanted.enumerated() {
            let record: CDStrandPick
            let match = existing.firstIndex { $0.strandID.caseInsensitiveCompare(strandID) == .orderedSame }
            if let index = match {
                record = existing.remove(at: index)
            } else {
                record = CDStrandPick(context: context)
                record.id = stableID(studentID: studentID, subject: subject, strandID: strandID)
                record.studentID = studentID
                record.subjectRaw = subject.rawValue
                record.strandID = strandID
                record.createdAt = now
                // The initializer stamps the clock's time; an unstamped copy has none.
                record.modifiedAt = stamped ? now : nil
                changed = true
            }
            if record.orderIndex != Int64(place) {
                record.orderIndex = Int64(place)
                changed = true
            }
            written.append(record)
        }
        for leftover in existing {
            context.delete(leftover)
            changed = true
        }
        if changed, stamped {
            for record in written where record.modifiedAt != now { record.modifiedAt = now }
        }
        return changed
    }

    // MARK: - One set per child and subject

    /// The most strands a child follows in a subject at once. Three since
    /// 2026-12-11 (Danny: ask before a third rather than dropping the oldest);
    /// Pick a strand asks before more than two (`UpNextStrandPicker`).
    static let maxPerSubject = 3

    /// When a pick was written, to the whole millisecond as CloudKit keeps it
    /// (`DataCleanupService.millisecondKey`); a pick never stamped (the
    /// launch pass's copy of an old key-value pick) is the oldest.
    static func stampKey(_ pick: CDStrandPick) -> Int64 {
        DataCleanupService.millisecondKey(pick.modifiedAt) ?? .min
    }

    /// A child's records in one subject, in order, cut to her current set:
    /// the ones written last, `maxPerSubject` strands at most. Two copies of
    /// one pick both stay; the id cleanup folds them.
    static func currentSet(_ records: [CDStrandPick]) -> [CDStrandPick] {
        guard let newest = records.map(stampKey).max() else { return [] }
        var strands: [String] = []
        return records.filter { stampKey($0) == newest }.sorted(by: precedes).filter { record in
            let strand = record.strandID.uppercased()
            if strands.contains(strand) { return true }
            guard strands.count < maxPerSubject else { return false }
            strands.append(strand)
            return true
        }
    }

    /// Deletes every pick outside its child's current set in its subject
    /// (`currentSet`): an older set a device wrote before it saw the newer
    /// one, a pick the launch pass copied after Danny's own arrived, a
    /// backup's older set beside the one here, a third strand. These are
    /// settings, not the children's records. A subject holding two copies
    /// of one pick is left to the id cleanup, and `mayPrune` can leave one
    /// for a later pass. Doesn't save. Returns how many went.
    @discardableResult
    static func keepCurrentSets(
        in context: NSManagedObjectContext, mayPrune: ([CDStrandPick]) -> Bool = { _ in true }
    ) -> Int {
        var pruned = 0
        for bySubject in allPicks(in: context).values {
            for records in bySubject.values {
                let current = currentSet(records)
                let ids = records.compactMap(\.id)
                guard current.count < records.count, Set(ids).count == ids.count, mayPrune(records) else { continue }
                for record in records where !current.contains(where: { $0 === record }) {
                    context.delete(record)
                    pruned += 1
                }
            }
        }
        if pruned > 0 {
            Logger.migration.info("Kept each child's newest Up next strands: \(pruned) older pick(s) deleted")
        }
        return pruned
    }
}
