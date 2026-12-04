import CoreData
import Foundation

// MARK: - Deduplicate Strands (schema 26)

nonisolated extension DataCleanupService {

    /// Two copies of one strand record (one id, two devices): the kept copy
    /// takes Danny's switches from either. "Whole class for now" on either
    /// stays on, since turning it off is the deliberate act a later edit
    /// makes on the kept copy; a mode or "needs first" the kept copy lacks is
    /// filled in. Its area and place are the kept copy's; its name is the
    /// one of the copy changed last (to the millisecond), so a rename made on
    /// one device isn't lost to the other copy's old name.
    static func mergeStrand(canonical: CDStrand, duplicate: CDStrand) {
        StrandService.fold(duplicate, into: canonical)
        let later = (millisecondKey(duplicate.modifiedAt) ?? .min) > (millisecondKey(canonical.modifiedAt) ?? .min)
        if later, !duplicate.name.trimmed().isEmpty, duplicate.name != canonical.name {
            canonical.name = duplicate.name
            canonical.modifiedAt = duplicate.modifiedAt
        }
    }

    /// Two copies of one pick (one child, subject and strand, written on two
    /// devices): the kept copy takes the later write's stamp and place, so
    /// it stays in the set it was last written with (`StrandPickStore
    /// .currentSet`) and isn't deleted with an older one.
    /// Two copies of one Up next mark: the one that decides it
    /// (`UpNextMarkStore.wins`) gives its state to the one kept.
    static func mergeUpNextMark(canonical: CDUpNextMark, duplicate: CDUpNextMark) {
        guard UpNextMarkStore.wins(duplicate, over: canonical) else { return }
        canonical.removedAt = duplicate.removedAt
        canonical.modifiedAt = duplicate.modifiedAt
    }

    static func mergeStrandPick(canonical: CDStrandPick, duplicate: CDStrandPick) {
        guard StrandPickStore.stampKey(duplicate) > StrandPickStore.stampKey(canonical) else { return }
        canonical.modifiedAt = duplicate.modifiedAt
        canonical.orderIndex = duplicate.orderIndex
    }

    /// Twins of one strand under two ids (one name in one area: two devices
    /// filing a lesson under a new sub-area before they sync, or a rename
    /// racing one), folded after every import as the launch pass folds them
    /// (`StrandService.mergeTwins`), once every copy is in iCloud
    /// (`DedupSyncState.mayFoldNameGroup`). Saves what it folds; returns how
    /// many twins went.
    static func foldStrandTwins(
        using context: NSManagedObjectContext, container: NSPersistentCloudKitContainer?
    ) -> Int {
        guard mayHaveStrandTwins(in: context) else { return 0 }
        let folded = StrandService.mergeTwins(in: context) { DedupSyncState.mayFoldNameGroup($0, container: container) }
        guard folded > 0 else { return 0 }
        return saveFolds(in: context) ? folded : 0
    }

    /// Each child's one set of picks in a subject: the set written last stays
    /// and older ones go (`StrandPickStore.keepCurrentSets`), once every copy
    /// is in iCloud. Saves what it deletes; returns how many picks went.
    static func keepOneStrandPickSet(
        using context: NSManagedObjectContext, container: NSPersistentCloudKitContainer?
    ) -> Int {
        guard mayHaveOlderPickSets(in: context) else { return 0 }
        let pruned = StrandPickStore.keepCurrentSets(in: context) {
            DedupSyncState.mayFoldNameGroup($0, container: container)
        }
        guard pruned > 0 else { return 0 }
        return saveFolds(in: context) ? pruned : 0
    }

    // MARK: - Pre-checks

    /// Whether two strands share a key, read from the area and name columns
    /// alone, so a clean store loads no strand into the context. True when
    /// it can't tell (unsaved changes, a failed read).
    private static func mayHaveStrandTwins(in context: NSManagedObjectContext) -> Bool {
        guard let rows = columns(["area", "name"], of: "Strand", in: context) else { return true }
        var seen = Set<String>()
        for row in rows {
            guard let key = StrandService.key(
                area: row["area"] as? String ?? "", name: row["name"] as? String ?? ""
            ) else { continue }
            if !seen.insert(key).inserted { return true }
        }
        return false
    }

    /// Whether a child holds picks of two writes, or more strands than she
    /// follows, in one subject, read from the columns alone. True when it
    /// can't tell.
    private static func mayHaveOlderPickSets(in context: NSManagedObjectContext) -> Bool {
        let names = ["studentID", "subjectRaw", "strandID", "modifiedAt"]
        guard let rows = columns(names, of: "StrandPick", in: context) else { return true }
        var stamps: [String: Set<Int64>] = [:]
        var strands: [String: Set<String>] = [:]
        for row in rows {
            let slot = "\((row["studentID"] as? String ?? "").uppercased())|\(row["subjectRaw"] as? String ?? "")"
            stamps[slot, default: []].insert(millisecondKey(row["modifiedAt"] as? Date) ?? .min)
            strands[slot, default: []].insert((row["strandID"] as? String ?? "").uppercased())
        }
        return stamps.values.contains { $0.count > 1 }
            || strands.values.contains { $0.count > StrandPickStore.maxPerSubject }
    }

    private static func columns(
        _ names: [String], of entity: String, in context: NSManagedObjectContext
    ) -> [NSDictionary]? {
        guard !context.hasChanges else { return nil }
        let request = NSFetchRequest<NSDictionary>(entityName: entity)
        request.resultType = .dictionaryResultType
        request.propertiesToFetch = names
        return try? context.fetch(request)
    }
}
