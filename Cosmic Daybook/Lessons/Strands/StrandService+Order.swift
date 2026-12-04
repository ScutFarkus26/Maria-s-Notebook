//
//  StrandService+Order.swift
//  Cosmic Daybook
//
//  An area's strands in the guide's order (`CDStrand.orderIndex`, schema 26;
//  plan "Library essentials", Step 3). The order lived in iCloud key-value
//  storage alone until now (`FilterOrderStore`); it lives on the strands, so
//  it syncs with them and a rename keeps it. The key-value order is still
//  written beside it for older builds, and it keeps the place of every name
//  in the order that isn't a strand: the unfiled lessons' band ("Ungrouped")
//  and a sub-area an older build filed with no strand yet.
//
//  A strand's place is its slot in the area's whole order, those other names
//  included, so a name the key-value order holds goes back among the strands
//  at the slot it had (`FilterOrderStore.savedSequenceOrder`).
//

import CoreData
import Foundation

/// A strand's name and its place among its area's strands.
nonisolated struct StrandPlace: Sendable, Equatable {
    let name: String
    let place: Int64
}

nonisolated extension StrandService {

    /// The area's strands with their places, in order; nil when the area has
    /// no strand records yet (the order is then the key-value one alone).
    static func orderedPlaces(inArea area: String, in context: NSManagedObjectContext) -> [StrandPlace]? {
        let trimmed = area.trimmed()
        guard !trimmed.isEmpty else { return nil }
        return places(strands(inArea: trimmed, in: context))[areaKey(trimmed)]
    }

    /// Every area's strands with their places, by `areaKey`, for a reader
    /// that works on a snapshot (the curriculum map's).
    static func allPlaces(in context: NSManagedObjectContext) -> [String: [StrandPlace]] {
        places(fetchAll(in: context))
    }

    /// Gives each of the area's strands its slot in `order`, the area's whole
    /// order (strands and the names that aren't, `SubAreaOrder.save`), as its
    /// place; a strand `order` leaves out goes after it, in the order it had.
    /// Writes only the places that change and returns those strands, for the
    /// caller to put back if its save fails. Doesn't save.
    @discardableResult
    static func applyOrder(
        _ order: [String], area: String, in context: NSManagedObjectContext, now: Date = Date()
    ) -> [CDStrand] {
        let trimmed = area.trimmed()
        guard !trimmed.isEmpty else { return [] }
        var slots: [String: Int64] = [:]
        for (slot, name) in order.enumerated() {
            guard let key = key(area: trimmed, name: name), slots[key] == nil else { continue }
            slots[key] = Int64(slot)
        }
        var after = Int64(order.count)
        var changed: [CDStrand] = []
        for strand in strands(inArea: trimmed, in: context) {
            let place: Int64
            if let key = key(of: strand), let slot = slots[key] {
                place = slot
            } else {
                place = after
                after += 1
            }
            guard strand.orderIndex != place else { continue }
            strand.orderIndex = place
            strand.modifiedAt = now
            changed.append(strand)
        }
        return changed
    }

    // MARK: - Private

    /// The area's live strands, in their order.
    private static func strands(inArea area: String, in context: NSManagedObjectContext) -> [CDStrand] {
        let request = CDFetchRequest(CDStrand.self)
        request.predicate = NSPredicate(format: "area =[c] %@", area)
        return context.safeFetch(request)
            .filter { !$0.isDeleted && key(of: $0) != nil }
            .sorted(by: orderPrecedes)
    }

    /// Each area's strands as places, in order, one per strand (a twin
    /// not yet folded is left out).
    private static func places(_ strands: [CDStrand]) -> [String: [StrandPlace]] {
        var seen = Set<String>()
        var result: [String: [StrandPlace]] = [:]
        for strand in strands.filter({ !$0.isDeleted }).sorted(by: orderPrecedes) {
            guard let key = key(of: strand), seen.insert(key).inserted else { continue }
            result[areaKey(strand.area), default: []].append(StrandPlace(name: strand.name, place: strand.orderIndex))
        }
        return result
    }
}
