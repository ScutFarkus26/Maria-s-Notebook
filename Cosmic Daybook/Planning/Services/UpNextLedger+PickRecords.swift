//
//  UpNextLedger+PickRecords.swift
//  Cosmic Daybook
//
//  Where the ledger keeps the children's strand picks as records (schema
//  26): `CDStrandPick` through `StrandPickStore`, each naming its strand by
//  id, so a renamed strand keeps every child's pick of it.
//

import CoreData
import Foundation

extension UpNextLedger {

    /// The children's strand picks as records.
    struct PickRecords {
        /// The child's picks by subject, for the subjects that have records.
        let read: (String) -> [UpNextSubject: [UpNextStrand]]
        /// Sets the child's strands in a subject; an empty list is "no strand".
        let write: ([UpNextStrand], UpNextSubject, String) -> Void

        /// The records in `context`. Reads look at the records as they were
        /// when first read; the caller saves what `write` changes.
        static func records(in context: NSManagedObjectContext) -> PickRecords {
            let snapshot = PickRecordsSnapshot()
            return PickRecords(
                read: { childID in
                    let picks = snapshot.picks ?? StrandPickStore.allPicks(in: context)
                    let strands = snapshot.strands ?? StrandService.Index(context: context)
                    (snapshot.picks, snapshot.strands) = (picks, strands)
                    return resolve(picks[childID.uppercased()] ?? [:], strands: strands)
                },
                write: { picked, subject, childID in
                    let index = StrandService.Index(context: context)
                    let ids = picked.compactMap { index.findOrCreate(area: $0.area, name: $0.sequence)?.id?.uuidString }
                    StrandPickStore.set(strandIDs: ids, subject: subject, studentID: childID, in: context)
                    (snapshot.picks, snapshot.strands) = (nil, nil)
                }
            )
        }

        /// Records kept in memory, for tests.
        static func inMemory() -> PickRecords {
            let box = PickRecordsBox()
            return PickRecords(
                read: { box.values[$0.uppercased()] ?? [:] },
                write: { strands, subject, child in box.values[child.uppercased(), default: [:]][subject] = strands }
            )
        }

        /// A child's records as strands: in each subject, the set written
        /// last (`StrandPickStore.currentSet`), so a set another device or
        /// a backup left beside it reads as it isn't there. A subject whose
        /// records name only strands no longer here reads as unset, so her
        /// picks fall back.
        private static func resolve(
            _ records: [UpNextSubject: [CDStrandPick]], strands: StrandService.Index
        ) -> [UpNextSubject: [UpNextStrand]] {
            var result: [UpNextSubject: [UpNextStrand]] = [:]
            for (subject, all) in records {
                let picks = StrandPickStore.currentSet(all)
                // Two copies of one pick (two devices, before the dedup) read once.
                var chosen: [UpNextStrand] = []
                for strand in picks.compactMap({ strands.strand(id: $0.strandID) }) {
                    let picked = UpNextStrand(area: strand.area, sequence: strand.name)
                    if !chosen.contains(picked) { chosen.append(picked) }
                }
                if !chosen.isEmpty || picks.contains(where: { $0.strandID.isEmpty }) { result[subject] = chosen }
            }
            return result
        }
    }

    /// This ledger reading and writing the children's picks as records in
    /// `context` too, unless it already has a place for them. A Sample Class
    /// context gets the Sample Class's own ledger (`forClass(of:)`).
    func withPickRecords(in context: NSManagedObjectContext) -> UpNextLedger {
        var ledger = forClass(of: context)
        if ledger.picks == nil { ledger.picks = .records(in: context) }
        return ledger
    }

    /// Renames a strand in the children's key-value picks after
    /// `StrandService.rename`, so an older build, which reads them by name,
    /// keeps following it. The records need nothing: they name it by id.
    func renameStrandInStoredPicks(area: String, from oldName: String, to newName: String, childIDs: [String]) {
        guard let oldKey = StrandService.key(area: area, name: oldName) else { return }
        for child in childIDs {
            let key = Self.strandsKeyPrefix + child
            let entries = read(key)
            var renamed = false
            let updated = entries.map { entry in
                let parts = entry.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
                guard parts.count == 3, StrandService.key(area: parts[1], name: parts[2]) == oldKey else {
                    return entry
                }
                renamed = true
                return "\(parts[0])|\(parts[1])|\(newName)"
            }
            if renamed { write(key, updated) }
        }
    }
}

/// The records `PickRecords.records(in:)` read, kept until it writes.
private final class PickRecordsSnapshot {
    var picks: [String: [UpNextSubject: [CDStrandPick]]]?
    var strands: StrandService.Index?
}

/// `PickRecords.inMemory()`'s picks.
private final class PickRecordsBox {
    var values: [String: [UpNextSubject: [UpNextStrand]]] = [:]
}
