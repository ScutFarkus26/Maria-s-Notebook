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
//  Nothing here saves; the caller saves with the rest of its change. Every
//  function runs on its context's queue.
//

import CoreData
import Foundation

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
    @discardableResult
    static func set(
        strandIDs: [String], subject: UpNextSubject, studentID: String,
        in context: NSManagedObjectContext, now: Date = Date()
    ) -> Bool {
        let wanted = strandIDs.isEmpty ? [""] : strandIDs
        var existing = picks(for: studentID, in: context)[subject] ?? []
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
                changed = true
            }
            if record.orderIndex != Int64(place) {
                record.orderIndex = Int64(place)
                record.modifiedAt = now
                changed = true
            }
        }
        for leftover in existing {
            context.delete(leftover)
            changed = true
        }
        return changed
    }
}
