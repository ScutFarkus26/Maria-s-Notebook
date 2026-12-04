import CoreData
import Foundation

// MARK: - Strand mirroring

extension SampleClassroomSeeder {
    /// A live strand as the Sample Class copies it: by id, with its place
    /// and Danny's Up next switches.
    struct StrandSnapshot {
        let id: UUID
        let name: String
        let area: String
        let orderIndex: Int64
        let wholeClassForNow: Bool
        let upNextModeRaw: String?
        let needsStrandID: String?
        let createdAt: Date?
    }

    static func strandSnapshots(from context: NSManagedObjectContext) -> [StrandSnapshot] {
        var seenIDs = Set<UUID>()
        return StrandService.fetchAll(in: context).sorted(by: StrandService.keeperPrecedes).compactMap { strand in
            guard let id = strand.id, seenIDs.insert(id).inserted else { return nil }
            return StrandSnapshot(
                id: id, name: strand.name, area: strand.area, orderIndex: strand.orderIndex,
                wholeClassForNow: strand.wholeClassForNow, upNextModeRaw: strand.upNextModeRaw,
                needsStrandID: strand.needsStrandID, createdAt: strand.createdAt
            )
        }
    }

    /// The live library's strands, copied into the Sample Class by id, so
    /// its lessons file under the same strands in the same order. A strand
    /// made in the Sample Class itself stays. Writes only what changes.
    static func mirror(strands: [StrandSnapshot], into context: NSManagedObjectContext) {
        var existing: [UUID: CDStrand] = [:]
        for strand in StrandService.fetchAll(in: context).sorted(by: StrandService.keeperPrecedes) {
            if let id = strand.id, existing[id] == nil { existing[id] = strand }
        }
        for snapshot in strands {
            let strand = existing[snapshot.id] ?? CDStrand(context: context)
            update(strand, \.id, to: snapshot.id)
            update(strand, \.name, to: snapshot.name)
            update(strand, \.area, to: snapshot.area)
            update(strand, \.orderIndex, to: snapshot.orderIndex)
            update(strand, \.wholeClassForNow, to: snapshot.wholeClassForNow)
            update(strand, \.upNextModeRaw, to: snapshot.upNextModeRaw)
            update(strand, \.needsStrandID, to: snapshot.needsStrandID)
            update(strand, \.createdAt, to: snapshot.createdAt)
            existing[snapshot.id] = strand
        }
    }

    private static func update<Value: Equatable>(
        _ strand: CDStrand, _ keyPath: ReferenceWritableKeyPath<CDStrand, Value>, to value: Value
    ) {
        if strand[keyPath: keyPath] != value { strand[keyPath: keyPath] = value }
    }
}
