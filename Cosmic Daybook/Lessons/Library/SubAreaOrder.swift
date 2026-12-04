// Cosmic Daybook/Lessons/Library/SubAreaOrder.swift

import CoreData
import Foundation

/// The guide's order for one area's sub-areas (sequences), as the Class Grid, the
/// Lessons map and `find_lessons` draw it, and the two ways to change it besides the
/// map's drag: Move Up / Move Down on a Class Grid band, and `reorder_lessons`'
/// `sub_areas` over MCP (2026-11-09).
///
/// Since schema 26 the order is the area's strands' places (`CDStrand.orderIndex`,
/// `StrandService+Order`), which sync with the strands and keep their place through a
/// rename. `FilterOrderStore` still writes it to iCloud key-value storage too
/// (`SyncedPreferencesStore`), for older builds and for an area with no strands yet.
/// Lessons filed under no sub-area are one band, which the stored order names
/// "Ungrouped" (the map's and the MCP tools' label) so it keeps the place the guide
/// gave it instead of always trailing the rest; it isn't a strand, so its place is the
/// key-value order's.
enum SubAreaOrder {

    /// The stored order's name for the lessons filed under no sub-area.
    static let ungroupedName = "Ungrouped"

    /// `named` (the area's sub-areas, as `LessonsViewModel.groups(for:lessons:)` gives
    /// them) with "" for the unfiled lessons at its stored place, when there are any.
    /// `strands` are the area's strand places, nil when it has none.
    static func withUngrouped(
        _ named: [String], hasUngrouped: Bool, area: String, strands: [StrandPlace]?
    ) -> [String] {
        guard hasUngrouped else { return named }
        let trimmedArea = area.trimmed()
        guard !trimmedArea.isEmpty else { return named + [""] }
        return FilterOrderStore.loadSequenceOrder(
            for: trimmedArea, existing: named + [ungroupedName], strands: strands
        )
        .map { isUngrouped($0) ? "" : $0 }
    }

    /// The same, with the area's strands read from `context`.
    static func withUngrouped(
        _ named: [String], hasUngrouped: Bool, area: String, in context: NSManagedObjectContext?
    ) -> [String] {
        withUngrouped(
            named, hasUngrouped: hasUngrouped, area: area,
            strands: context.flatMap { StrandService.orderedPlaces(inArea: area, in: $0) }
        )
    }

    /// `full` after `sequence` moves `step` places (-1 up, +1 down) among `visible`,
    /// the bands on screen; any sub-area a filter hides keeps its slot. Nil when
    /// `sequence` is already at that edge, or isn't on screen. "" is the unfiled band.
    static func moving(_ sequence: String, by step: Int, visible: [String], in full: [String]) -> [String]? {
        guard step != 0,
              let from = visible.firstIndex(where: { same($0, sequence) }),
              visible.indices.contains(from + step)
        else { return nil }
        var reordered = visible
        reordered.swapAt(from, from + step)
        return FilterOrderStore.applyingVisibleOrder(
            reordered.map(stored), to: full.map(stored)
        )?.map { isUngrouped($0) ? "" : $0 }
    }

    /// The area's full order after a drag in the Lessons map put the rows on screen
    /// into `visibleOrder`; `named` is the area's sub-areas in their current order.
    /// The map drags only named sub-areas, so the unfiled band's stored place is
    /// carried through here: saving the named ones alone sent it back to the bottom.
    /// Nil when `visibleOrder` doesn't line up with the area (see
    /// `FilterOrderStore.applyingVisibleOrder`).
    static func applying(
        visibleOrder: [String], toNamed named: [String], area: String, in context: NSManagedObjectContext?
    ) -> [String]? {
        let full = withUngrouped(named, hasUngrouped: true, area: area, in: context)
        return FilterOrderStore.applyingVisibleOrder(visibleOrder.map(stored), to: full.map(stored))
    }

    /// Saves `order` (sub-area names, "" or "Ungrouped" for the unfiled band) as the
    /// area's order. It is folded into the area's whole order first (`wholeOrder`), so a
    /// sub-area the caller doesn't show (one holding only notes for the guide, which no
    /// grid lists, or an empty one) keeps its slot. Then each strand takes its slot as
    /// its place (`StrandService.applyOrder`), `save` saves them, and only once that
    /// went through is the key-value order written. A failed save puts the strands'
    /// places back and writes nothing. Returns whether the order was saved.
    @discardableResult
    static func save(
        _ order: [String], area: String, in context: NSManagedObjectContext,
        using save: (NSManagedObjectContext) -> Bool
    ) -> Bool {
        let trimmedArea = area.trimmed()
        guard !trimmedArea.isEmpty else { return false }
        let whole = wholeOrder(order.map(stored), area: trimmedArea, in: context)
        // Takes back only this move on a failed save, leaving the guide's other unsaved edits.
        let transaction = ContextMutationTransaction(context: context)
        let changed = StrandService.applyOrder(whole, area: trimmedArea, in: context)
        guard changed.isEmpty || save(context) else {
            transaction.rollback()
            // A strand put back can still read as edited with nothing changed.
            for strand in changed where strand.changedValues().isEmpty {
                context.refresh(strand, mergeChanges: false)
            }
            return false
        }
        transaction.commit()
        FilterOrderStore.saveSequenceOrder(whole, for: trimmedArea)
        return true
    }

    /// `order` folded into the area's whole saved order: the names it lists take the
    /// slots they hold there, in its order, and every other name keeps its own. A name
    /// the saved order lacks joins it at the end first.
    static func wholeOrder(_ order: [String], area: String, in context: NSManagedObjectContext) -> [String] {
        var saved = FilterOrderStore.savedSequenceOrder(
            for: area, strands: StrandService.orderedPlaces(inArea: area, in: context)
        )
        for name in order where !saved.contains(where: { same($0, name) }) {
            saved.append(name)
        }
        guard order.count > 1 else { return saved }
        return FilterOrderStore.applyingVisibleOrder(order, to: saved)
            ?? order + saved.filter { name in !order.contains { same($0, name) } }
    }

    // MARK: - Private

    private static func stored(_ name: String) -> String {
        name.trimmed().isEmpty ? ungroupedName : name
    }

    private static func isUngrouped(_ name: String) -> Bool {
        same(name, ungroupedName)
    }

    private static func same(_ lhs: String, _ rhs: String) -> Bool {
        lhs.normalizedForComparison() == rhs.normalizedForComparison()
    }
}
