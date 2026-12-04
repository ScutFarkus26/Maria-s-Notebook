// Cosmic Daybook/Components/FilterOrderStore.swift

import Combine
import CoreData
import Foundation

/// Helper responsible for persisting and retrieving the order of areas and of each area's
/// sequences (sub-areas). Sections have no stored order: they follow their lessons
/// (`LessonSectionGrouping`). The keys an older build wrote for them
/// ("Lessons.SectionOrder.…") are left unread.
///
/// A sub-area order syncs between the guide's devices through `SyncedPreferencesStore`
/// (iCloud key-value storage) since 2026-11-09; before that it lived in each device's
/// UserDefaults, which the store still reads when iCloud holds nothing for an area, so
/// an order saved earlier is kept and goes up to iCloud the next time it's changed.
/// Another device's change resets the cache here (`noteExternalChange`) and is
/// announced by `remoteSequenceOrderChanges()` for the screens to reload.
///
/// Since schema 26 an area's order is its strands' (`CDStrand.orderIndex`, read through
/// `StrandService.orderedPlaces`), which sync as records and keep their place through a
/// rename; the key-value order is the fallback for an area with no strands, is still
/// written for older builds, and keeps the place of the names that aren't strands (the
/// unfiled band, "Ungrouped"). Every reader passes the strands or the context to read
/// them from, so no screen reads the key-value order where another reads the strands.
enum FilterOrderStore {

    /// Every area's sub-area order is stored under this prefix plus the area's name.
    nonisolated static let sequenceOrderKeyPrefix = "Lessons.SequenceOrder."
    private static let groupOrderPrefix = sequenceOrderKeyPrefix

    private static var cachedSequenceOrders: [String: [String]] = [:]

    /// Moves on whenever a saved order may have changed, so a result built from
    /// the saved orders (the Lessons map's layout) knows to build again.
    private(set) static var revision = 0

    private static func normalized(_ s: String) -> String {
        s.normalizedForComparison()
    }

    // MARK: Areas

    // The caches below hold the *saved* order, never the merged result. Merging drops
    // whatever the caller didn't pass in `existing`, so caching the result let one
    // narrowed call — the Checklist while its filter field is in use, the map under a
    // chip filter — throw away the saved position of everything absent at that moment.
    // Both screens then read that shortened list back and re-appended the missing
    // names alphabetically, and the order stayed wrong for the rest of the launch.

    /// The areas in the caller's order, each spelling once. Nothing ever
    /// saved an area order, so there is no saved one to read; the merge still
    /// collapses two spellings of one area.
    static func loadAreaOrder(existing: [String]) -> [String] {
        mergeOrder(saved: [], existing: existing)
    }

    // MARK: Groups (Tracks)

    /// The area's sub-areas in the guide's order, narrowed to `existing` (the names the
    /// caller has), with any the order doesn't hold after it in the caller's order.
    /// `strands` are the area's strand places (`StrandService.orderedPlaces`), nil when
    /// it has none.
    static func loadSequenceOrder(for area: String, existing: [String], strands: [StrandPlace]?) -> [String] {
        mergeOrder(saved: savedSequenceOrder(for: area, strands: strands), existing: existing)
    }

    /// The same, with the area's strands read from `context`.
    static func loadSequenceOrder(
        for area: String, existing: [String], in context: NSManagedObjectContext?
    ) -> [String] {
        loadSequenceOrder(
            for: area, existing: existing,
            strands: context.flatMap { StrandService.orderedPlaces(inArea: area, in: $0) }
        )
    }

    /// The area's whole saved order. With strands, each at its place, and every name the
    /// key-value order holds that isn't a strand (the unfiled band's "Ungrouped", a
    /// sub-area an older build filed with no strand yet) back among them at its slot
    /// there: a strand's place is its slot in that same whole order. With none, the
    /// key-value order.
    static func savedSequenceOrder(for area: String, strands: [StrandPlace]?) -> [String] {
        let stored = storedSequenceOrder(for: area)
        guard let strands, !strands.isEmpty else { return stored }
        let strandNames = Set(strands.map { normalized($0.name) })
        var others = stored.enumerated().filter { !strandNames.contains(normalized($0.element)) }[...]
        var result: [String] = []
        result.reserveCapacity(strands.count + others.count)
        for strand in strands {
            // A name in slot n goes before the strands placed at n or later.
            while let next = others.first, Int64(next.offset) <= strand.place {
                result.append(next.element)
                others = others.dropFirst()
            }
            result.append(strand.name)
        }
        result.append(contentsOf: others.map(\.element))
        return result
    }

    /// The key-value order alone, as an older build reads it.
    private static func storedSequenceOrder(for area: String) -> [String] {
        let key = groupOrderPrefix + normalized(area)
        if let cached = cachedSequenceOrders[key] { return cached }
        let saved = SyncedPreferencesStore.shared.get(key: key) as? [String] ?? []
        cachedSequenceOrders[key] = saved
        return saved
    }

    /// Writes the key-value order. `SubAreaOrder.save` calls it once the strands' places
    /// are saved.
    static func saveSequenceOrder(_ order: [String], for area: String) {
        let key = groupOrderPrefix + normalized(area)
        cachedSequenceOrders[key] = order
        SyncedPreferencesStore.shared.set(order as Any?, forKey: key)
        revision += 1
    }

    /// Renames `old` to `new` in the area's key-value order, so an older build keeps a
    /// renamed strand's place.
    static func renameStoredSequence(_ old: String, to new: String, in area: String) {
        var stored = storedSequenceOrder(for: area)
        guard let slot = stored.firstIndex(where: { normalized($0) == normalized(old) }) else { return }
        stored[slot] = new
        saveSequenceOrder(stored, for: area)
    }

    // MARK: Cache control

    /// Whether `key` holds an area's sub-area order.
    nonisolated static func isSequenceOrderKey(_ key: String) -> Bool {
        key.hasPrefix(sequenceOrderKeyPrefix)
    }

    /// Another device changed an area's sub-area order, settled for a moment so a burst
    /// of moves reloads once: its key-value order (the cache is already reset when this
    /// fires) or, since schema 26, its strands (call `resetCache()` so a layout built from
    /// the order builds again).
    static func remoteSequenceOrderChanges() -> some Publisher<Void, Never> {
        let keyValue = NotificationCenter.default.publisher(for: .syncedPreferencesDidChange)
            // @Sendable: filter closures run on the posting thread.
            .filter { @Sendable note in
                let changed = note.userInfo?["changedKeys"] as? [String] ?? []
                return changed.contains(where: isSequenceOrderKey)
            }
            .map { @Sendable _ in () }
        let strands = NotificationCenter.default.publisher(for: .presentationDataDidChange)
            .filter { @Sendable note in
                let changed = note.userInfo?[PersistentHistoryProcessor.changedEntityNamesKey] as? Set<String>
                return changed?.contains(strandEntityName) ?? false
            }
            .map { @Sendable _ in () }
        return keyValue.merge(with: strands)
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
    }

    /// The entity whose records hold the order (schema 26).
    nonisolated static let strandEntityName = "Strand"

    /// Called by `SyncedPreferencesStore` when iCloud brings in another device's
    /// preferences: drops the cached orders those keys may have changed. Nil keys
    /// (a first download or an account change) mean any of them may have.
    static func noteExternalChange(changedKeys: [String]?) {
        guard changedKeys?.contains(where: isSequenceOrderKey) ?? true else { return }
        resetCache()
    }

    static func resetCache() {
        cachedSequenceOrders.removeAll()
        revision += 1
    }

    // MARK: Partial reorder

    /// Rewrites `saved` so the names in `visibleOrder` read in that order, each landing
    /// in a slot one of them already held. Names absent from `visibleOrder` keep their
    /// positions untouched.
    ///
    /// This is what lets a screen showing a filtered subset reorder what it can see
    /// without speaking for what it can't: saving the short list wholesale would drop
    /// every hidden name's stored position and re-append it alphabetically on the next
    /// read. Returns nil when the two lists don't line up — a stale `visibleOrder`
    /// naming something `saved` no longer has, or naming it twice.
    static func applyingVisibleOrder(_ visibleOrder: [String], to saved: [String]) -> [String]? {
        guard visibleOrder.count > 1 else { return nil }
        let visibleKeys = Set(visibleOrder.map(normalized))
        guard visibleKeys.count == visibleOrder.count else { return nil }

        let slots = saved.indices.filter { visibleKeys.contains(normalized(saved[$0])) }
        guard slots.count == visibleOrder.count else { return nil }

        var result = saved
        for (slot, name) in zip(slots, visibleOrder) {
            result[slot] = name
        }
        return result
    }

    // MARK: Merge helper

    /// The saved order, narrowed to what the caller actually has, with anything the
    /// saved order doesn't mention appended in the caller's own order.
    ///
    /// Names are matched normalized rather than by exact string. A sub-area saved as
    /// "Equivalence" and shown as "equivalence" is one sub-area, and matching it
    /// literally read the second spelling as new and sent that whole band to the
    /// bottom of the grid — while the screen that happened to spell it the saved way
    /// still looked right. Two spellings of one name collapse to the first the caller
    /// listed, so neither grid draws the same band twice.
    private static func mergeOrder(saved: [String], existing: [String]) -> [String] {
        var unplaced: [String: String] = [:]
        var callerOrder: [String] = []
        callerOrder.reserveCapacity(existing.count)
        for item in existing {
            let key = normalized(item)
            guard unplaced[key] == nil else { continue }
            unplaced[key] = item
            callerOrder.append(item)
        }

        var result: [String] = []
        result.reserveCapacity(existing.count)
        for item in saved {
            if let spelling = unplaced.removeValue(forKey: normalized(item)) {
                result.append(spelling)
            }
        }
        result.append(contentsOf: callerOrder.filter { unplaced[normalized($0)] != nil })
        return result
    }
}
