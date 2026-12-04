import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The schema 26 launch pass (`StrandRecordsPass`, plan "Library essentials",
/// Step 3) on an in-memory notebook laid out like Danny's: two areas with
/// sub-areas, one spelled two ways, lessons filed under none, a stored sub-area
/// order with Ungrouped placed in it, children's Up next picks, a Not a lesson
/// mark, and an old parsha key on a History lesson and on a Parsha lesson.
/// It runs twice with nothing new the second time, and a second device's run
/// before the two sync makes records with the same ids, which the dedup folds
/// into one of each. Never the real notebook.
@Suite("Strand records launch pass")
@MainActor
struct StrandRecordsPassTests {

    /// Two children's ids, as `UpNextLedger` keys their picks.
    private static let ava = "0A0A0A0A-0000-4000-8000-00000000000A"
    private static let bea = "0B0B0B0B-0000-4000-8000-00000000000B"

    /// The lessons by name, each with the same id on every "device".
    private static let lessonIDs: [String: UUID] = Dictionary(uniqueKeysWithValues: [
        "Numeration 1", "Numeration 2", "Initial notes", "Long division", "Stamp game", "Fractions 1",
        "Free work", "Nouns", "Verbs", "Word study", "The flood", "Noach"
    ].map { ($0, UUID(stableFrom: "strand-pass-test|\($0)")) })

    private struct Notebook {
        let context: NSManagedObjectContext
        let lessons: [String: CDLesson]
        func lesson(_ name: String) throws -> CDLesson { try #require(lessons[name]) }
    }

    /// One device's notebook before the pass: lessons only.
    private func makeNotebook() throws -> Notebook {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        var lessons: [String: CDLesson] = [:]
        func add(_ name: String, _ area: String, _ sequence: String, parsha: String? = nil) {
            let lesson = CDLesson(context: context)
            lesson.id = Self.lessonIDs[name]
            lesson.name = name
            lesson.area = area
            lesson.sequence = sequence
            lesson.parshaKey = parsha
            lessons[name] = lesson
        }
        add("Numeration 1", "Math", "Numeration")
        add("Numeration 2", "Math", "Numeration")
        add("Initial notes", "Math", "Numeration")
        add("Long division", " math", "operations ")
        add("Stamp game", "Math", "Operations")
        add("Fractions 1", "Math", "Fractions")
        add("Free work", "Math", "")
        add("Nouns", "Language", "Grammar")
        add("Verbs", "Language", "Grammar")
        add("Word study", "Language", "Word Study")
        add("The flood", "History", "Early Humans", parsha: "noach")
        add("Noach", "Parsha", "Bereishit", parsha: "noach")
        #expect(CoreDataTestHelpers.save(context))
        return Notebook(context: context, lessons: lessons)
    }

    /// What iCloud key-value storage held: Math's order with Ungrouped second
    /// (Language has none), Ava's picks with no Language strand, Bea's two Math
    /// strands, and Initial notes marked Not a lesson.
    private var seeds: StrandRecordsPass.Seeds {
        StrandRecordsPass.Seeds(
            orders: ["math": ["Fractions", "Ungrouped", "Numeration", "Operations", "Gone"]],
            picks: [
                Self.ava: ["math|Math|Numeration", "language||"],
                Self.bea: ["math|Math|Fractions", "math|Math|Operations"]
            ],
            notALessons: [Self.lessonIDs["Initial notes"]?.uuidString ?? ""]
        )
    }

    private func count<T: NSManagedObject>(_ type: T.Type, in context: NSManagedObjectContext) throws -> Int {
        try context.count(for: CDFetchRequest(T.self))
    }

    private static let newEntities = ["Strand", "StrandPick", "ParshaConnection"]

    private func recordIDs(_ entity: String, in context: NSManagedObjectContext) throws -> [UUID] {
        let request = NSFetchRequest<NSManagedObject>(entityName: entity)
        return try context.fetch(request).compactMap { $0.value(forKey: "id") as? UUID }
    }

    private func lowered(_ names: [String]?) -> [String]? {
        names?.map { $0.lowercased() }
    }

    // MARK: - One run

    @Test("The pass makes each strand once, in the stored order, and files every lesson under it")
    func makesStrandsInOrder() throws {
        let notebook = try makeNotebook()
        let context = notebook.context
        let outcome = StrandRecordsPass.run(using: context, seeds: seeds)
        #expect(CoreDataTestHelpers.save(context))

        #expect(outcome.strandsMade == 7, "Math 3, Language 2, History 1, Parsha 1")
        #expect(outcome.lessonsLinked == 11, "every filed lesson; Free work has no sub-area")
        #expect(try count(CDStrand.self, in: context) == 7)
        // A strand takes the spelling its first lesson (by id) gives it.
        let mathNames = lowered(StrandService.orderedNames(inArea: "Math", in: context))
        #expect(mathNames == ["fractions", "numeration", "operations"])
        #expect(lowered(StrandService.orderedNames(inArea: "Language", in: context)) == ["grammar", "word study"])

        // Places are the stored slots, the unfiled band's slot (1) left free.
        let math = StrandService.Index(context: context).strands(inArea: "Math")
        #expect(math.map(\.orderIndex) == [0, 2, 3])
        let operations = try #require(math.last)
        let longDivision = try notebook.lesson("Long division")
        #expect(longDivision.strandID == operations.id?.uuidString, "one strand, two spellings")
        #expect(try notebook.lesson("Stamp game").strandID == operations.id?.uuidString)
        #expect(try notebook.lesson("Free work").strandID == nil)
        #expect(operations.id == StrandService.stableID(area: "Math", name: "Operations"))
    }

    @Test("Picks, notes and parsha connections come over from key-value storage")
    func movesPicksNotesAndConnections() throws {
        let notebook = try makeNotebook()
        let context = notebook.context
        let outcome = StrandRecordsPass.run(using: context, seeds: seeds)
        #expect(CoreDataTestHelpers.save(context))

        let ava = StrandPickStore.picks(for: Self.ava, in: context)
        let numeration = try #require(StrandService.stableID(area: "Math", name: "Numeration")?.uuidString)
        #expect(ava[.math]?.map(\.strandID) == [numeration])
        #expect(ava[.language]?.map(\.strandID) == [""], "no strand chosen stays chosen")
        let bea = StrandPickStore.picks(for: Self.bea, in: context)
        let fractions = try #require(StrandService.stableID(area: "Math", name: "Fractions")?.uuidString)
        let operations = try #require(StrandService.stableID(area: "Math", name: "Operations")?.uuidString)
        #expect(bea[.math]?.map(\.strandID) == [fractions, operations])
        #expect(outcome.picksMade == 4)

        #expect(try notebook.lesson("Initial notes").isTeacherNote)
        #expect(try !notebook.lesson("Numeration 1").isTeacherNote)
        #expect(outcome.notesMarked == 1)

        let flood = try notebook.lesson("The flood")
        let connections = (flood.parshaConnections as? Set<CDParshaConnection>) ?? []
        #expect(connections.map(\.key) == ["noach"])
        #expect(connections.first?.kind == CDParshaConnection.Kind.parsha.rawValue)
        #expect(flood.parshaKey == "noach", "the old key stays")
        let noach = try notebook.lesson("Noach")
        #expect(((noach.parshaConnections as? Set<CDParshaConnection>) ?? []).isEmpty,
                "a Parsha lesson is the parsha, not tied to one")
        #expect(outcome.connectionsMade == 1)
        #expect(outcome.twinsFolded == 0)
    }

    @Test("A second run changes nothing, and a pick Danny changed since is left alone")
    func secondRunChangesNothing() throws {
        let notebook = try makeNotebook()
        let context = notebook.context
        StrandRecordsPass.run(using: context, seeds: seeds)
        #expect(CoreDataTestHelpers.save(context))
        let fractions = try #require(StrandService.stableID(area: "Math", name: "Fractions")?.uuidString)
        StrandPickStore.set(strandIDs: [fractions], subject: .math, studentID: Self.ava, in: context)
        #expect(CoreDataTestHelpers.save(context))
        let counts = try [count(CDStrand.self, in: context), count(CDStrandPick.self, in: context),
                          count(CDParshaConnection.self, in: context)]

        let again = StrandRecordsPass.run(using: context, seeds: seeds)

        #expect(!again.changedAnything)
        #expect(!context.hasChanges)
        #expect(try [count(CDStrand.self, in: context), count(CDStrandPick.self, in: context),
                     count(CDParshaConnection.self, in: context)] == counts)
        #expect(StrandPickStore.picks(for: Self.ava, in: context)[.math]?.map(\.strandID) == [fractions])
    }

    @Test("A strand added after the pass goes after the area's others; a lesson unmarked stays a lesson")
    func laterRunsAddOnly() throws {
        let notebook = try makeNotebook()
        let context = notebook.context
        StrandRecordsPass.run(using: context, seeds: seeds)
        // Danny makes the note a lesson again, which clears its Up next mark too.
        let notes = try notebook.lesson("Initial notes")
        #expect(TeacherNoteMark.set(false, on: notes, ledger: .inMemory()))
        var unmarked = seeds
        unmarked.notALessons = []
        let squaring = CDLesson(context: context)
        squaring.id = UUID()
        squaring.name = "Squaring"
        squaring.area = "Math"
        squaring.sequence = "Squaring"
        #expect(CoreDataTestHelpers.save(context))

        let again = StrandRecordsPass.run(using: context, seeds: unmarked)

        #expect(again.strandsMade == 1)
        #expect(StrandService.orderedNames(inArea: "Math", in: context)?.last == "Squaring")
        #expect(!notes.isTeacherNote)
        #expect(again.notesMarked == 0)
    }

    // MARK: - Two devices

    @Test("Two devices running the pass before they sync make the same records; the dedup keeps one of each")
    func twoDevicesFold() throws {
        let first = try makeNotebook()
        let second = try makeNotebook()
        StrandRecordsPass.run(using: first.context, seeds: seeds)
        StrandRecordsPass.run(using: second.context, seeds: seeds)
        #expect(CoreDataTestHelpers.save(first.context))
        #expect(CoreDataTestHelpers.save(second.context))
        let ids = try Self.newEntities.map { Set(try recordIDs($0, in: first.context)) }

        // The second device's records arrive on the first.
        copyRecords(from: second, into: first)
        #expect(CoreDataTestHelpers.save(first.context))
        #expect(try count(CDStrand.self, in: first.context) == 14)

        // While both copies are here, a child's strands read once each.
        var ledger = UpNextLedger.inMemory()
        ledger.picks = .records(in: first.context)
        #expect(ledger.strandPicks(for: Self.bea)[.math]?.count == 2)

        DataCleanupService.deduplicateAllModels(
            using: first.context,
            scope: DeduplicationScope(insertedEntities: ["Strand", "StrandPick", "ParshaConnection"])
        )
        #expect(StrandService.mergeTwins(in: first.context) == 0)
        #expect(CoreDataTestHelpers.save(first.context))

        let after = try Self.newEntities.map { try recordIDs($0, in: first.context) }
        #expect(after.map(\.count) == ids.map(\.count), "one of each")
        #expect(after.map { Set($0) } == ids, "the same ids")
        #expect(StrandPickStore.picks(for: Self.bea, in: first.context)[.math]?.count == 2,
                "a pick is never taken for its own copy's twin")
        let flood = try first.lesson("The flood")
        #expect(((flood.parshaConnections as? Set<CDParshaConnection>) ?? []).count == 1)
        #expect(lowered(StrandService.orderedNames(inArea: "Math", in: first.context))
                == ["fractions", "numeration", "operations"])
    }

    @Test("A device that already has the other's strands makes none of its own")
    func laterDeviceReusesStrands() throws {
        let notebook = try makeNotebook()
        let context = notebook.context
        StrandRecordsPass.run(using: context, seeds: seeds)
        #expect(CoreDataTestHelpers.save(context))
        // The pass's flag is per device: the second device runs it on synced records.
        let outcome = StrandRecordsPass.run(using: context, seeds: seeds)
        #expect(outcome.strandsMade == 0 && outcome.picksMade == 0 && outcome.connectionsMade == 0)
    }

    /// Inserts a copy of every strand, pick and connection in `source` into
    /// `target`, with the same ids: what iCloud brings down from a device
    /// that ran the pass on its own.
    private func copyRecords(from source: Notebook, into target: Notebook) {
        for entity in Self.newEntities {
            let request = NSFetchRequest<NSManagedObject>(entityName: entity)
            for record in (try? source.context.fetch(request)) ?? [] {
                let copy = NSEntityDescription.insertNewObject(forEntityName: entity, into: target.context)
                for name in record.entity.attributesByName.keys {
                    copy.setValue(record.value(forKey: name), forKey: name)
                }
                if record.entity.relationshipsByName["lesson"] != nil,
                   let lesson = record.value(forKey: "lesson") as? CDLesson {
                    copy.setValue(target.lessons[lesson.name], forKey: "lesson")
                }
            }
        }
    }

    // MARK: - When it runs

    @Test("It runs once per device, after the first download, with nothing else unsaved")
    func runsOnceWhenDue() throws {
        let notebook = try makeNotebook()
        let context = notebook.context
        let defaults = try #require(UserDefaults(suiteName: "StrandRecordsPassTests-\(UUID().uuidString)"))

        #expect(StrandRecordsPass.runIfDue(
            using: context, seeds: seeds, firstDownloadPending: true, defaults: defaults
        ) == nil, "lessons still on their way down would get strands of their own")
        #expect(StrandRecordsPass.runIfDue(
            using: context, seeds: nil, firstDownloadPending: false, defaults: defaults
        ) == nil, "no seeds, no run")
        try notebook.lesson("Nouns").name = "Nouns, unsaved"
        #expect(StrandRecordsPass.runIfDue(
            using: context, seeds: seeds, firstDownloadPending: false, defaults: defaults
        ) == nil, "someone else's unsaved edit is never saved with it")
        context.rollback()

        let outcome = StrandRecordsPass.runIfDue(
            using: context, seeds: seeds, firstDownloadPending: false, defaults: defaults
        )
        #expect(outcome?.strandsMade == 7)
        #expect(!context.hasChanges)
        #expect(defaults.bool(forKey: UserDefaultsKeys.strandRecordsDone))
        #expect(StrandRecordsPass.runIfDue(
            using: context, seeds: seeds, firstDownloadPending: false, defaults: defaults
        ) == nil, "done once")
    }

    @Test("A restore and a Re-download clear the done flag, so the pass looks again")
    func restoreClearsTheFlag() {
        #expect(BackupService.launchRepairFlagsClearedByRestore.contains(UserDefaultsKeys.strandRecordsDone))
    }
}
