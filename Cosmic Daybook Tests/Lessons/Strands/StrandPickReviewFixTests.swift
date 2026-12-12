import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The cold review of schema 26's strands (plan "Library essentials", Step 3
/// review fixes), picks: a child keeps one set of picks per subject (a write
/// stamps its whole set, a pick the launch pass copied from the old
/// key-value pick loses to one Danny made, older sets go after an import);
/// a pick whose strand has no lessons falls back; two copies of one strand
/// keep the name changed last. In-memory stores only.
@Suite("Strand review fixes: picks")
@MainActor
struct StrandPickReviewFixTests {

    private static let ava = "0A0A0A0A-0000-4000-8000-00000000000A"

    private func makeContext() throws -> NSManagedObjectContext {
        try CoreDataTestHelpers.makeInMemoryStack().viewContext
    }

    @discardableResult
    private func filed(
        _ name: String, _ area: String, _ sequence: String, in context: NSManagedObjectContext
    ) -> CDLesson {
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: name, area: area, sequence: sequence)
        StrandService.assign(lesson)
        return lesson
    }

    @discardableResult
    private func pick(
        _ strandID: String, place: Int64 = 0, stamp: Date?, child: String = ava,
        in context: NSManagedObjectContext
    ) -> CDStrandPick {
        let record = CDStrandPick(context: context)
        record.id = StrandPickStore.stableID(studentID: child, subject: .math, strandID: strandID)
        record.studentID = child
        record.subjectRaw = UpNextSubject.math.rawValue
        record.strandID = strandID
        record.orderIndex = place
        record.modifiedAt = stamp
        return record
    }

    // MARK: - 4. One set of picks per child and subject

    @Test("A write stamps every record of the set it writes")
    func setStampsTheWholeSet() throws {
        let context = try makeContext()
        let first = Date(timeIntervalSince1970: 1_800_000_000)
        let second = first.addingTimeInterval(3_600)
        StrandPickStore.set(strandIDs: ["X", "Z"], subject: .math, studentID: Self.ava, in: context, now: first)
        StrandPickStore.set(strandIDs: ["X", "Y"], subject: .math, studentID: Self.ava, in: context, now: second)

        let records = try #require(StrandPickStore.picks(for: Self.ava, in: context)[.math])
        #expect(records.map(\.strandID) == ["X", "Y"])
        #expect(records.allSatisfy { $0.modifiedAt == second }, "one write, one stamp")
    }

    @Test("A pick Danny made wins over one a later launch pass copied from the old key-value pick")
    func deliberatePickBeatsMigratedOne() throws {
        // The Mac: Danny moves Ava from Fractions to Decimals.
        let mac = try makeContext()
        filed("Halves", "Math", "Fractions", in: mac)
        let decimals = try #require(StrandService.assign(filed("Tenths", "Math", "Decimals", in: mac)))
        let decimalsID = try #require(decimals.id?.uuidString)
        let picked = Date().addingTimeInterval(-3_600)
        StrandPickStore.set(strandIDs: [decimalsID], subject: .math, studentID: Self.ava, in: mac, now: picked)
        #expect(CoreDataTestHelpers.save(mac))

        // The iPad's first launch on the new build, an hour later, before the
        // Mac's records arrive: its key-value copy still says Fractions.
        let iPad = try makeContext()
        filed("Halves", "Math", "Fractions", in: iPad)
        filed("Tenths", "Math", "Decimals", in: iPad)
        let seeds = StrandRecordsPass.Seeds(picks: [Self.ava: ["math|Math|Fractions"]])
        #expect(StrandRecordsPass.run(using: iPad, seeds: seeds, now: Date()).picksMade == 1)
        #expect(CoreDataTestHelpers.save(iPad))

        // The iPad's pick reaches the Mac.
        for record in iPad.safeFetch(CDFetchRequest(CDStrandPick.self)) {
            let copy = CDStrandPick(context: mac)
            for name in record.entity.attributesByName.keys {
                copy.setValue(record.value(forKey: name), forKey: name)
            }
        }
        #expect(CoreDataTestHelpers.save(mac))
        #expect(StrandPickStore.picks(for: Self.ava, in: mac)[.math]?.count == 2)

        var ledger = UpNextLedger.inMemory()
        ledger.picks = .records(in: mac)
        let decimalsStrand = UpNextStrand(area: "Math", sequence: "Decimals")
        #expect(ledger.strandPicks(for: Self.ava)[.math] == [decimalsStrand], "read as Danny left it")

        DataCleanupService.deduplicateAllModels(
            using: mac, scope: DeduplicationScope(insertedEntities: ["StrandPick"])
        )
        let left = StrandPickStore.picks(for: Self.ava, in: mac)[.math] ?? []
        #expect(left.map(\.strandID) == [decimalsID], "the copied pick goes")
    }

    @Test("Older sets go, the newest keeps three strands at most, and another child's picks are left")
    func olderSetsPruned() throws {
        let context = try makeContext()
        let first = Date(timeIntervalSince1970: 1_800_000_000)
        let second = first.addingTimeInterval(60)
        pick("A", stamp: nil, in: context)
        pick("B", stamp: first, in: context)
        pick("C", place: 1, stamp: first, in: context)
        pick("D", stamp: second, in: context)
        pick("E", place: 1, stamp: second, in: context)
        pick("F", place: 2, stamp: second, in: context)
        pick("G", place: 3, stamp: second, in: context)
        let bea = "0B0B0B0B-0000-4000-8000-00000000000B"
        pick("A", stamp: nil, child: bea, in: context)
        #expect(CoreDataTestHelpers.save(context))

        DataCleanupService.deduplicateAllModels(
            using: context, scope: DeduplicationScope(insertedEntities: ["StrandPick"])
        )
        #expect(StrandPickStore.picks(for: Self.ava, in: context)[.math]?.map(\.strandID) == ["D", "E", "F"])
        #expect(StrandPickStore.picks(for: bea, in: context)[.math]?.map(\.strandID) == ["A"])
    }

    @Test("Two copies of one pick keep the later write's stamp and place, so the newest set keeps that strand")
    func sameIDPickKeepsLaterStamp() throws {
        let context = try makeContext()
        let first = Date(timeIntervalSince1970: 1_800_000_000)
        let second = first.addingTimeInterval(60)
        // One device wrote [X, Y]; another, before it saw that, wrote [X, Z].
        pick("X", stamp: first, in: context).createdAt = first
        pick("Y", place: 1, stamp: first, in: context).createdAt = first
        pick("X", stamp: second, in: context).createdAt = second
        pick("Z", place: 1, stamp: second, in: context).createdAt = second
        // The launch pass's unstamped copy of X beside the set Danny made, [Y, X].
        let bea = "0B0B0B0B-0000-4000-8000-00000000000B"
        pick("X", stamp: nil, child: bea, in: context).createdAt = first
        pick("Y", stamp: second, child: bea, in: context).createdAt = second
        pick("X", place: 1, stamp: second, child: bea, in: context).createdAt = second
        #expect(CoreDataTestHelpers.save(context))

        DataCleanupService.deduplicateAllModels(
            using: context, scope: DeduplicationScope(insertedEntities: ["StrandPick"])
        )
        #expect(StrandPickStore.picks(for: Self.ava, in: context)[.math]?.map(\.strandID) == ["X", "Z"])
        #expect(StrandPickStore.picks(for: bea, in: context)[.math]?.map(\.strandID) == ["Y", "X"])
    }

    @Test("Folding a strand's twins keeps the pick written later, so her newest set keeps the strand")
    func twinFoldKeepsTheNewerPick() throws {
        let context = try makeContext()
        let keeper = CDStrand(context: context)
        keeper.area = "Math"
        keeper.name = "Operations"
        keeper.createdAt = Date(timeIntervalSince1970: 1_000)
        let twin = CDStrand(context: context)
        twin.area = "Math"
        twin.name = "Operations"
        twin.createdAt = Date(timeIntervalSince1970: 2_000)
        let keeperID = try #require(keeper.id?.uuidString)
        let twinID = try #require(twin.id?.uuidString)
        let first = Date(timeIntervalSince1970: 1_800_000_000)
        let second = first.addingTimeInterval(60)
        // An older set on the keeper, and the newer one naming the twin second.
        pick(keeperID, stamp: first, in: context)
        pick("A", stamp: second, in: context)
        pick(twinID, place: 1, stamp: second, in: context)
        #expect(CoreDataTestHelpers.save(context))

        #expect(StrandService.mergeTwins(in: context) == 1)
        let records = StrandPickStore.picks(for: Self.ava, in: context)[.math] ?? []
        #expect(StrandPickStore.currentSet(records).map(\.strandID) == ["A", keeperID])
    }

    @Test("A clean store's strands and picks aren't loaded by the cleanup after an import")
    func cleanStoreLoadsNothing() async throws {
        let stack = try CoreDataTestHelpers.makeInMemoryStack()
        let context = stack.viewContext
        let fractions = try #require(StrandService.assign(filed("Halves", "Math", "Fractions", in: context)))
        let decimals = try #require(StrandService.assign(filed("Tenths", "Math", "Decimals", in: context)))
        let ids = [fractions, decimals].compactMap { $0.id?.uuidString }
        StrandPickStore.set(strandIDs: ids, subject: .math, studentID: Self.ava, in: context)
        #expect(CoreDataTestHelpers.save(context))

        let background = stack.newBackgroundContext()
        let (results, registered) = await background.perform {
            let scope = DeduplicationScope(insertedEntities: ["Strand", "StrandPick"])
            let results = DataCleanupService.deduplicateAllModels(using: background, scope: scope)
            return (results, background.registeredObjects.count)
        }
        #expect(results.isEmpty)
        #expect(registered == 0, "the pass left \(registered) objects registered")
    }

    // MARK: - 5. A pick whose strand has no lessons falls back

    private struct Picked {
        let context: NSManagedObjectContext
        let ledger: UpNextLedger
        let today: Date
        let numeration: [CDLesson]

        func currentMath() -> [UpNextStrand]? {
            UpNextLoader(context: context, ledger: ledger).load(today: today)
                .input.currentStrands[StrandPickReviewFixTests.ava]?[.math]
        }
    }

    /// Ava, given Fractions 1, with Numeration picked through the app (a
    /// record and the key-value copy), on a Monday.
    private func pickedNumeration() throws -> Picked {
        let context = try CoreDataTestHelpers.makeContext()
        func lessons(_ sequence: String) -> [CDLesson] {
            (1...3).map { number in
                let lesson = filed("\(sequence) \(number)", "Math", sequence, in: context)
                lesson.orderInSequence = Int64(number)
                return lesson
            }
        }
        let fractions = lessons("Fractions")
        let numeration = lessons("Numeration")
        let child = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava", lastName: "Upper", level: .upper)
        child.id = UUID(uuidString: Self.ava)
        _ = PresentationFactory.makePresented(
            lesson: fractions[0], students: [child], presentedAt: try CoreDataTestHelpers.day("2026-11-02"),
            context: context
        )
        #expect(CoreDataTestHelpers.save(context))
        let ledger = UpNextLedger.inMemory()
        ledger.withPickRecords(in: context).setStrands(
            [UpNextStrand(area: "Math", sequence: "Numeration")], subject: .math, for: Self.ava
        )
        #expect(CoreDataTestHelpers.save(context))
        return Picked(
            context: context, ledger: ledger, today: try CoreDataTestHelpers.day("2026-11-30"),
            numeration: numeration
        )
    }

    @Test("A picked strand whose lessons all moved away falls back to her latest lesson's strand")
    func emptyStrandFallsBack() throws {
        let picked = try pickedNumeration()
        #expect(picked.currentMath() == [UpNextStrand(area: "Math", sequence: "Numeration")])

        for lesson in picked.numeration {
            lesson.sequence = "Number Work"
            StrandService.assign(lesson)
        }
        #expect(CoreDataTestHelpers.save(picked.context))

        #expect(picked.currentMath() == [UpNextStrand(area: "Math", sequence: "Fractions")])
    }

    @Test("A pick whose strand record kept an old name reads the key-value copy another device renamed")
    func staleNameReadsRenamedCopy() throws {
        let picked = try pickedNumeration()
        // Another device renamed the strand: its lessons and the key-value
        // pick say Number Sense; this device's copy of the strand kept the
        // old name through the duplicate cleanup.
        for lesson in picked.numeration { lesson.sequence = "Number Sense" }
        picked.ledger.renameStrandInStoredPicks(
            area: "Math", from: "Numeration", to: "Number Sense", childIDs: [Self.ava]
        )
        #expect(CoreDataTestHelpers.save(picked.context))

        #expect(picked.currentMath() == [UpNextStrand(area: "Math", sequence: "Number Sense")])
    }

    @Test("Two copies of one strand keep the name of the copy changed last")
    func sameIDCopiesKeepTheLaterName() throws {
        let context = try makeContext()
        let id = UUID()
        let older = CDStrand(context: context)
        older.id = id
        older.area = "Math"
        older.name = "Fractions"
        older.createdAt = Date(timeIntervalSince1970: 1_000)
        older.modifiedAt = Date(timeIntervalSince1970: 1_000)
        let renamed = CDStrand(context: context)
        renamed.id = id
        renamed.area = "Math"
        renamed.name = "Fractions I"
        renamed.createdAt = Date(timeIntervalSince1970: 2_000)
        renamed.modifiedAt = Date(timeIntervalSince1970: 5_000)
        #expect(CoreDataTestHelpers.save(context))

        DataCleanupService.deduplicateAllModels(
            using: context, scope: DeduplicationScope(insertedEntities: ["Strand"])
        )
        let left = StrandService.fetchAll(in: context)
        #expect(left.count == 1)
        #expect(left.first?.name == "Fractions I")
        #expect(left.first?.createdAt == Date(timeIntervalSince1970: 1_000))
    }
}
