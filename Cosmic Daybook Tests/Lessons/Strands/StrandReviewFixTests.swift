import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The cold review of schema 26's strands (plan "Library essentials", Step 3
/// review fixes), renames and twins: a rename takes only the lessons still
/// filed under the strand and refuses a name only lessons carry; strand twins
/// are folded after every import, never the reserved "Retired (merged)"
/// strand, and a switch turned off stays off through a twin. In-memory
/// stores only. Picks and their fallback: `StrandPickReviewFixTests`.
@Suite("Strand review fixes: renames and twins")
@MainActor
struct StrandReviewFixTests {

    private func makeContext() throws -> NSManagedObjectContext {
        try CoreDataTestHelpers.makeInMemoryStack().viewContext
    }

    /// A lesson filed under `area` › `sequence` and linked to its strand, as
    /// every write path files one.
    @discardableResult
    private func filed(
        _ name: String, _ area: String, _ sequence: String, in context: NSManagedObjectContext
    ) -> CDLesson {
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: name, area: area, sequence: sequence)
        StrandService.assign(lesson)
        return lesson
    }

    private func strand(_ area: String, _ name: String, in context: NSManagedObjectContext) throws -> CDStrand {
        try #require(StrandService.Index(context: context).strand(area: area, name: name))
    }

    // MARK: - 1. A rename takes only the lessons still filed under the strand

    @Test("A rename leaves a lesson an older build moved away where it was moved, and only relinks it")
    func renameLeavesMovedLessons() throws {
        let context = try makeContext()
        let staying = filed("Halves", "Math", "Fractions", in: context)
        let movedWithin = filed("Tenths", "Math", "Fractions", in: context)
        let movedOut = filed("Rays", "Math", "Fractions", in: context)
        filed("Place value", "Math", "Decimals", in: context)
        let fractions = try strand("Math", "Fractions", in: context)
        let fractionsID = try #require(fractions.id?.uuidString)
        // An older build moves two lessons by their text alone: the link stays.
        movedWithin.sequence = "Decimals"
        movedOut.area = "Geometry"
        movedOut.sequence = "Lines"
        #expect(CoreDataTestHelpers.save(context))
        #expect(movedWithin.strandID == fractionsID && movedOut.strandID == fractionsID)

        #expect(try StrandService.rename(fractions, to: "Fractions I") == 1)

        #expect(staying.sequence == "Fractions I")
        #expect(movedWithin.sequence == "Decimals", "the move isn't undone")
        #expect(movedOut.area == "Geometry" && movedOut.sequence == "Lines", "no phantom sub-area in Geometry")
        let decimals = try strand("Math", "Decimals", in: context)
        #expect(movedWithin.strandID == decimals.id?.uuidString, "its link follows where it is filed")
        let lines = try strand("Geometry", "Lines", in: context)
        #expect(movedOut.strandID == lines.id?.uuidString)
    }

    @Test("A rename takes a lesson filed under an area spelled with spaces")
    func renameFindsAreaSpelledWithSpaces() throws {
        let context = try makeContext()
        let linked = filed("Halves", "Math", "Fractions", in: context)
        // An older build's lesson: the area has a stray space and no strand link.
        let unlinked = CoreDataTestHelpers.seedLesson(
            in: context, name: "Thirds", area: "Math ", sequence: "Fractions"
        )
        #expect(CoreDataTestHelpers.save(context))

        #expect(try StrandService.rename(try strand("Math", "Fractions", in: context), to: "Parts") == 2)
        #expect(linked.sequence == "Parts")
        #expect(unlinked.sequence == "Parts")
    }

    @Test("A merged-away lesson still linked to the strand stays retired and hidden after a rename")
    func renameLeavesRetiredLessons() throws {
        let context = try makeContext()
        filed("Halves", "Math", "Fractions", in: context)
        let retired = filed("Halves (twin)", "Math", "Fractions", in: context)
        let fractions = try strand("Math", "Fractions", in: context)
        // Retired by its text; its link not moved yet.
        retired.sequence = LessonRetirement.strandName
        #expect(CoreDataTestHelpers.save(context))
        #expect(retired.strandID == fractions.id?.uuidString)

        try StrandService.rename(fractions, to: "Fractions I")

        #expect(retired.isRetired, "still filed under Retired (merged)")
        #expect(retired.sequence == LessonRetirement.strandName)
        #expect(!retired.isGivable)
        let reserved = try strand("Math", LessonRetirement.strandName, in: context)
        #expect(retired.strandID == reserved.id?.uuidString)
    }

    // MARK: - 2. A rename refuses a name only lessons carry

    @Test("A rename to a sub-area that exists only as lessons' text is refused; changing only the capitals isn't")
    func renameRefusesTextOnlySubArea() throws {
        let context = try makeContext()
        let halves = filed("Halves", "Math", "Fractions", in: context)
        // A sub-area an older build made: lessons, no strand record yet.
        let pointNine = CoreDataTestHelpers.seedLesson(
            in: context, name: "Point nine", area: " math", sequence: "Decimals "
        )
        #expect(CoreDataTestHelpers.save(context))
        let fractions = try strand("Math", "Fractions", in: context)
        #expect(StrandService.Index(context: context).strand(area: "Math", name: "Decimals") == nil)

        #expect(throws: StrandService.RenameError.nameTaken("Decimals")) {
            try StrandService.rename(fractions, to: "decimals")
        }
        #expect(fractions.name == "Fractions" && halves.sequence == "Fractions", "nothing renamed")
        #expect(pointNine.sequence == "Decimals ")
        #expect(try StrandService.rename(fractions, to: "FRACTIONS") == 1, "only the capitals: the same strand")
    }

    // MARK: - 3. Twins folded after every import

    private struct Twins {
        let keeper: CDStrand
        let twin: CDStrand
        let onTwin: CDLesson
    }

    /// Two records of Math › `name` under two ids, a lesson on each, as two
    /// devices' records arrive after the launch pass ran.
    @discardableResult
    private func seedTwins(in context: NSManagedObjectContext, name: String = "Operations") -> Twins {
        let keeper = CDStrand(context: context)
        keeper.area = "Math"
        keeper.name = name
        keeper.createdAt = Date(timeIntervalSince1970: 1_000)
        let twin = CDStrand(context: context)
        twin.area = " math"
        twin.name = name.lowercased()
        twin.createdAt = Date(timeIntervalSince1970: 2_000)
        let onKeeper = CoreDataTestHelpers.seedLesson(in: context, name: "A", area: "Math", sequence: name)
        onKeeper.strandID = keeper.id?.uuidString
        let onTwin = CoreDataTestHelpers.seedLesson(in: context, name: "B", area: "Math", sequence: name)
        onTwin.strandID = twin.id?.uuidString
        return Twins(keeper: keeper, twin: twin, onTwin: onTwin)
    }

    @Test("Twins that arrive after the launch pass are folded by the dedup after the import")
    func importFoldsTwins() throws {
        let context = try makeContext()
        let twins = seedTwins(in: context)
        #expect(CoreDataTestHelpers.save(context))

        DataCleanupService.deduplicateAllModels(
            using: context, scope: DeduplicationScope(insertedEntities: ["Strand"])
        )

        #expect(twins.twin.isDeleted || twins.twin.managedObjectContext == nil)
        #expect(StrandService.fetchAll(in: context).count == 1)
        #expect(twins.onTwin.strandID == twins.keeper.id?.uuidString)
        #expect(!context.hasChanges, "the fold is saved")
    }

    @Test("Twins wait while their copies aren't in iCloud yet")
    func twinsWaitForICloud() throws {
        let context = try makeContext()
        seedTwins(in: context)
        #expect(CoreDataTestHelpers.save(context))

        let scope = DeduplicationScope(insertedEntities: ["Strand"])
        DedupSyncState.$recordNameOverride.withValue({ _ in nil }, operation: {
            DataCleanupService.deduplicateAllModels(using: context, scope: scope)
        })
        #expect(StrandService.fetchAll(in: context).count == 2, "waiting deletes nothing")
    }

    @Test("The reserved Retired (merged) strand's twins are never folded, so a merge's undo still finds its strand")
    func reservedTwinsLeftAlone() throws {
        let context = try makeContext()
        let twins = seedTwins(in: context, name: LessonRetirement.strandName)
        let twinID = twins.onTwin.strandID
        #expect(CoreDataTestHelpers.save(context))

        #expect(StrandService.mergeTwins(in: context) == 0)
        DataCleanupService.deduplicateAllModels(
            using: context, scope: DeduplicationScope(insertedEntities: ["Strand"])
        )
        #expect(StrandService.fetchAll(in: context).count == 2)
        #expect(twins.onTwin.strandID == twinID)
        #expect(twins.onTwin.isRetired)
    }

    @Test("Twins made within one millisecond keep the lower id, as on a device that reads them from iCloud")
    func twinKeeperToTheMillisecond() throws {
        let context = try makeContext()
        let twins = seedTwins(in: context)
        let made = Date(timeIntervalSince1970: 1_800_000_000.123)
        // The lower id made a fraction of a millisecond later: CloudKit keeps
        // both times as .123, so every device must keep the lower id.
        let ids = [UUID(), UUID()].sorted { $0.uuidString < $1.uuidString }
        twins.keeper.id = ids[0]
        twins.keeper.createdAt = made.addingTimeInterval(0.0004)
        twins.twin.id = ids[1]
        twins.twin.createdAt = made
        #expect(CoreDataTestHelpers.save(context))

        #expect(StrandService.mergeTwins(in: context) == 1)
        #expect(StrandService.fetchAll(in: context).map(\.id) == [ids[0]])
    }

    @Test("Whole class for now turned off stays off through a twin, before the fold and after it")
    func switchOffHoldsThroughTwins() throws {
        let context = try makeContext()
        let twins = seedTwins(in: context, name: "Intro")
        twins.keeper.wholeClassForNow = true
        twins.twin.wholeClassForNow = true
        #expect(CoreDataTestHelpers.save(context))
        let loader = UpNextLoader(context: context, ledger: .inMemory())
        let intro = UpNextStrand(area: "Math", sequence: "Intro")
        #expect(loader.wholeClassStrands(library: loader.lineLibrary()) == [intro])

        // Settings' row and set_strand both reach the strand the index keeps.
        StrandService.setWholeClassForNow(false, for: [twins.keeper])
        #expect(CoreDataTestHelpers.save(context))
        #expect(loader.wholeClassStrands(library: loader.lineLibrary()).isEmpty, "off for the planner")

        StrandService.mergeTwins(in: context)
        #expect(CoreDataTestHelpers.save(context))
        #expect(!twins.keeper.wholeClassForNow, "and still off once the twins are one")
        #expect(loader.wholeClassStrands(library: loader.lineLibrary()).isEmpty)
    }
}
