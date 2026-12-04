import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Plan "Lessons essentials", step 8 (schema 27): Up next's marks copied
/// from iCloud key-value storage into `CDUpNextMark` records once, read the
/// same afterwards, written to both, and safe when two Macs copy them.
@Suite("Up next marks as records (schema 27)")
@MainActor
struct UpNextMarkRecordsTests {
    private static let ava = "6E1C4F0A-0000-4000-8000-000000000001"
    private static let ben = "6E1C4F0A-0000-4000-8000-000000000002"
    private static let lesson = "6E1C4F0A-0000-4000-8000-0000000000A1"
    private static let plan = "6E1C4F0A-0000-4000-8000-0000000000B1"

    /// Key-value storage kept in memory, readable by the test.
    final class Store {
        var values: [String: [String]] = [:]
        var ledger: UpNextLedger {
            UpNextLedger(read: { self.values[$0] ?? [] }, write: { self.values[$0] = $1 })
        }
    }

    private func makeContext() throws -> NSManagedObjectContext {
        try CoreDataTestHelpers.makeInMemoryStack().viewContext
    }

    /// One entry for each kind of mark kept as records, and one for a key that isn't.
    private func seededStore() -> Store {
        let store = Store()
        let p = UpNextLedger.keyPrefix
        store.values = [
            UpNextLedger.notReadyKey(Self.ava): ["\(Self.lesson)|2026-11-30"],
            UpNextLedger.heldKey: ["2026-12-01#\(Self.ben)|\(Self.lesson)"],
            UpNextLedger.postponedKey: ["2026-12-02#\(Self.lesson)|\(Self.ava),\(Self.ben)"],
            UpNextLedger.notGivenKey: [Self.plan],
            UpNextLedger.countsAsKey: ["\(Self.plan)|math"],
            UpNextLedger.writtenKeyPrefix + "2026-12-03": [Self.plan, "6E1C4F0A-0000-4000-8000-0000000000B2"],
            p + "notToday.2026-12-03": [Self.ava]
        ]
        return store
    }

    private func seeds(_ store: Store) -> UpNextMarkRecordsPass.Seeds {
        UpNextMarkRecordsPass.Seeds(entries: store.values.filter { UpNextLedger.keepsRecords($0.key) })
    }

    private func seedChildren(in context: NSManagedObjectContext) {
        for id in [Self.ava, Self.ben] {
            let child = CoreDataTestHelpers.seedStudent(in: context, firstName: id == Self.ava ? "Ava" : "Ben")
            child.id = UUID(uuidString: id)
        }
    }

    @Test("The pass copies every kept mark, reads the same entry for entry, and makes nothing the second time")
    func passCopiesOnce() throws {
        let context = try makeContext()
        seedChildren(in: context)
        let store = seededStore()
        let censusBefore = LibraryCleanUp.marks(in: context, ledger: store.ledger)

        #expect(UpNextMarkRecordsPass.run(using: context, seeds: seeds(store)) == 7)
        #expect(CoreDataTestHelpers.save(context))
        #expect(UpNextMarkRecordsPass.run(using: context, seeds: seeds(store)) == 0, "a second run copies nothing")
        #expect(!context.hasChanges)

        let records = UpNextMarkStore.allRecords(in: context)
        #expect(records.count == 7)
        #expect(records.allSatisfy { $0.modifiedAt == nil && $0.removedAt == nil }, "copies are unstamped")
        #expect(!records.contains { $0.key.contains("notToday") }, "Not today stays in key-value storage alone")

        // With key-value storage emptied, the records alone read the same.
        let recordsOnly = Store().ledger.withRecords(in: context)
        for (key, entries) in store.values where UpNextLedger.keepsRecords(key) {
            #expect(Set(recordsOnly.read(key)) == Set(entries), "\(key)")
        }
        #expect(LibraryCleanUp.marks(in: context, ledger: store.ledger) == censusBefore, "the census is unchanged")
        #expect(LibraryCleanUp.marks(in: context, ledger: Store().ledger) == censusBefore)
    }

    @Test("runIfDue runs once per device, and again after its flag is cleared")
    func runIfDueOnce() throws {
        let context = try makeContext()
        let suite = "UpNextMarkRecordsTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = seededStore()

        #expect(UpNextMarkRecordsPass.runIfDue(
            using: context, seeds: seeds(store), firstDownloadPending: true, defaults: defaults
        ) == nil, "not during the first download")
        #expect(UpNextMarkRecordsPass.runIfDue(
            using: context, seeds: seeds(store), firstDownloadPending: false, defaults: defaults
        ) == 7)
        #expect(!context.hasChanges, "it saved")
        #expect(UpNextMarkRecordsPass.runIfDue(
            using: context, seeds: seeds(store), firstDownloadPending: false, defaults: defaults
        ) == nil, "done")
        defaults.removeObject(forKey: UserDefaultsKeys.upNextMarkRecordsDone)
        #expect(UpNextMarkRecordsPass.runIfDue(
            using: context, seeds: seeds(store), firstDownloadPending: false, defaults: defaults
        ) == 0, "after a restore it looks again and finds nothing new")
        #expect(UpNextMarkStore.allRecords(in: context).count == 7)
    }

    @Test("Two Macs copying the same marks end with one record each after the dedup")
    func twoMacsFold() throws {
        let mac = try makeContext()
        let iMac = try makeContext()
        let store = seededStore()
        UpNextMarkRecordsPass.run(using: mac, seeds: seeds(store))
        UpNextMarkRecordsPass.run(using: iMac, seeds: seeds(store))
        #expect(CoreDataTestHelpers.save(mac))
        #expect(CoreDataTestHelpers.save(iMac))

        for record in UpNextMarkStore.allRecords(in: iMac) {
            let copy = CDUpNextMark(context: mac)
            for name in record.entity.attributesByName.keys {
                copy.setValue(record.value(forKey: name), forKey: name)
            }
        }
        #expect(CoreDataTestHelpers.save(mac))
        #expect(UpNextMarkStore.allRecords(in: mac).count == 14)

        DataCleanupService.deduplicateAllModels(using: mac, scope: DeduplicationScope(insertedEntities: ["UpNextMark"]))
        #expect(UpNextMarkStore.allRecords(in: mac).count == 7)
        let ledger = Store().ledger.withRecords(in: mac)
        #expect(ledger.notGivenPlans == [Self.plan])
    }

    @Test("A mark cleared on one Mac stays cleared when the other Mac's copy and key-value storage still hold it")
    func clearedBeatsCopy() throws {
        let mac = try makeContext()
        let store = seededStore()
        let ledger = store.ledger.withRecords(in: mac)
        ledger.clearNotReady(childID: Self.ava, lessonID: Self.lesson)
        #expect(CoreDataTestHelpers.save(mac))
        #expect(store.values[UpNextLedger.notReadyKey(Self.ava)]?.isEmpty ?? true, "written to both")

        // The other Mac, before it saw that, copied the mark from its storage.
        let copy = CDUpNextMark(context: mac)
        copy.id = UpNextMarkStore.stableID(key: UpNextLedger.notReadyKey(Self.ava), entry: "\(Self.lesson)|2026-11-30")
        copy.key = UpNextLedger.notReadyKey(Self.ava)
        copy.entry = "\(Self.lesson)|2026-11-30"
        copy.createdAt = Date()
        copy.modifiedAt = nil // the launch pass's copies are unstamped
        #expect(CoreDataTestHelpers.save(mac))
        // And key-value storage there still holds it.
        let stale = seededStore()
        #expect(stale.ledger.withRecords(in: mac).notReady(for: Self.ava).isEmpty)

        DataCleanupService.deduplicateAllModels(using: mac, scope: DeduplicationScope(insertedEntities: ["UpNextMark"]))
        let left = UpNextMarkStore.records(key: UpNextLedger.notReadyKey(Self.ava), in: mac)
        #expect(left.count == 1)
        #expect(left.first?.removedAt != nil)
        #expect(stale.ledger.withRecords(in: mac).notReady(for: Self.ava).isEmpty)
    }

    @Test("The newest stamp decides an entry; at a tie, a removal wins")
    func newestWins() throws {
        let context = try makeContext()
        let first = Date(timeIntervalSince1970: 1_800_000_000)
        let second = first.addingTimeInterval(60)
        func mark(removed: Bool, stamp: Date?) -> CDUpNextMark {
            let mark = CDUpNextMark(context: context)
            mark.id = UpNextMarkStore.stableID(key: UpNextLedger.notGivenKey, entry: Self.plan)
            mark.key = UpNextLedger.notGivenKey
            mark.entry = Self.plan
            mark.removedAt = removed ? stamp ?? first : nil
            mark.modifiedAt = stamp
            return mark
        }
        let live = mark(removed: false, stamp: second)
        let cleared = mark(removed: true, stamp: first)
        let unstamped = mark(removed: false, stamp: nil)
        #expect(UpNextMarkStore.wins(live, over: cleared))
        #expect(UpNextMarkStore.wins(cleared, over: unstamped))
        let tie = mark(removed: true, stamp: second)
        #expect(UpNextMarkStore.wins(tie, over: live))
        #expect(!UpNextMarkStore.wins(live, over: tie))
    }

    @Test("Writes go to records and key-value storage; keys not kept make no record")
    func writesBoth() throws {
        let context = try makeContext()
        let store = Store()
        let ledger = store.ledger.withRecords(in: context)
        let day = try #require(UpNextLedger.day(from: "2026-12-03"))
        ledger.markNotReady(childID: Self.ava, lessonID: Self.lesson, on: day)
        ledger.setCountsAs(.math, planID: Self.plan)
        ledger.setNotToday(true, childID: Self.ava, on: day)
        ledger.requestTopUp(on: day)

        #expect(store.values[UpNextLedger.notReadyKey(Self.ava)]?.count == 1)
        #expect(store.values[UpNextLedger.countsAsKey] == ["\(Self.plan)|math"])
        let records = UpNextMarkStore.allRecords(in: context)
        #expect(Set(records.map(\.key)) == [UpNextLedger.notReadyKey(Self.ava), UpNextLedger.countsAsKey])
        #expect(records.allSatisfy { $0.modifiedAt != nil }, "Danny's own marks are stamped")

        ledger.setCountsAs(nil, planID: Self.plan)
        #expect(store.values[UpNextLedger.countsAsKey]?.isEmpty ?? true)
        #expect(ledger.countsAs.isEmpty)
        #expect(UpNextMarkStore.records(key: UpNextLedger.countsAsKey, in: context).first?.removedAt != nil)
    }
}
