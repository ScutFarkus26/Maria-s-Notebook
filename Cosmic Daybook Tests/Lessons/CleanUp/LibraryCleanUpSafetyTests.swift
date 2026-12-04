import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The checks behind "no student record lost" (plan "Library clean-up,
/// safely"): the census compare catches each kind of loss it claims to; a
/// merge survives the next launch's repairs and duplicate cleanup; the Step 3
/// launch pass keeps every record under the census; and a rehearsal runs on
/// a copy restored from a backup without touching the notebook. In-memory
/// notebooks only.
@Suite("Library clean-up: the safety checks")
@MainActor
struct LibraryCleanUpSafetyTests {

    // MARK: - The compare catches what it claims to

    @Test("A deleted record, changed children, date or state, and an unplanned move each show as a problem")
    func compareCatchesEachLoss() throws {
        let fixture = try LibraryCleanUpFixture.make()
        let before = fixture.census()
        let context = fixture.context
        func problems() -> [LibraryCensusCompare.ProblemKind] {
            let outcome = LibraryCensusCompare.compare(before: before, after: fixture.census())
            context.rollback()
            return outcome.problems.map(\.kind)
        }
        func first<T: NSManagedObject>(_ type: T.Type, _ format: String, _ args: CVarArg...) throws -> T {
            let request = CDFetchRequest(T.self)
            request.predicate = NSPredicate(format: format, argumentArray: args)
            return try #require(context.safeFetch(request).first)
        }
        let retired = fixture.retiredID

        context.delete(try first(CDWorkModel.self, "lessonID == %@", retired))
        #expect(Set(problems()).isSuperset(of: [.missing, .totalsDiffer]))

        try first(CDLessonAssignment.self, "stateRaw == %@", "draft").studentIDs = [LibraryCleanUpFixture.maya]
        #expect(problems().contains(.childrenChanged))

        try first(CDYearPlanEntry.self, "lessonID == %@", retired).plannedDate = Date.distantFuture
        #expect(problems() == [.dateChanged])

        try first(CDLessonPresentation.self, "lessonID == %@", retired).stateRaw = "mastered"
        #expect(problems() == [.stateChanged])

        try first(CDNote.self, "lessonID == %@", retired).lessonID = fixture.other.id?.uuidString
        #expect(problems().contains(.movedNotPlanned), "moved to a lesson no merge named")

        insertExtraNote(fixture)
        #expect(problems().contains(.new))

        #expect(problems().isEmpty, "rolled back, the notebook compares clean")
    }

    private func insertExtraNote(_ fixture: LibraryCleanUpFixture) {
        let note = fixture.insert("Note", ["lessonID": fixture.keptID, "body": "Extra"]) as? CDNote
        note?.scope = .all
    }

    // MARK: - After the next launch

    @Test("A merge stands through the next launch's repairs and duplicate cleanup; only the named entry changes")
    func mergeSurvivesTheNextLaunch() throws {
        let fixture = try LibraryCleanUpFixture.make()
        let context = fixture.context
        // The launch before the merge: entries already put right.
        YearPlanEntryRepair.repairAll(in: context)
        #expect(CoreDataTestHelpers.save(context))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let (plan, _) = try LibraryCleanUp.merge(
            fixture.pair, in: context, ledger: fixture.ledger, files: LibraryCleanUpFiles(folder: folder),
            backupName: nil
        )
        let merged = fixture.census()

        // The next launch, and another device's view of it.
        DataCleanupService.deduplicateAllModels(using: context)
        DataCleanupService.mergeSameNameLessons(using: context)
        StrandRecordsPass.run(using: context, seeds: StrandRecordsPass.Seeds())
        StrandRecordsPass.run(using: context, seeds: StrandRecordsPass.Seeds())
        StrandService.mergeTwins(in: context)
        YearPlanEntryRepair.repairAll(in: context)
        #expect(CoreDataTestHelpers.save(context))

        #expect(!fixture.retired.isDeleted && fixture.retired.isRetired, "the retired twin is never folded away")
        #expect(fixture.retired.parshaKey == nil)
        let connections = (fixture.kept.parshaConnections as? Set<CDParshaConnection>) ?? []
        #expect(connections.map(\.key) == ["noach"], "the strand pass didn't take the parsha tie back")
        let outcome = LibraryCensusCompare.compare(before: merged, after: fixture.census())
        #expect(outcome.problems.count == 1, "\(outcome.summary)")
        #expect(outcome.problems.first?.kind == .dateChanged)
        #expect(outcome.problems.first?.detail.contains("a year-plan entry for Ben A") == true)
        #expect(plan.notes.contains { $0.hasPrefix("Ben A:") }, "the dry run said so beforehand")
    }

    // MARK: - The Step 3 launch pass under the census

    /// Ids the same on every "device".
    private static let lessonIDs: [String: UUID] = Dictionary(uniqueKeysWithValues: [
        "Stamp game", "Long division", "Nouns", "Initial notes", "The flood", "Noach"
    ].map { ($0, UUID(stableFrom: "census-pass-test|\($0)")) })
    private static let maya = LibraryCleanUpFixture.maya
    private static let ben = LibraryCleanUpFixture.ben

    /// A notebook as it was before schema 26: lessons with no strands, a
    /// parsha key with no connection, children's records, and Up next's
    /// picks and Not a lesson mark in key-value storage.
    private func preStrandNotebook(withRecords: Bool) throws -> NSManagedObjectContext {
        let context = try CoreDataTestHelpers.makeContext()
        func add(_ name: String, _ area: String, _ sequence: String, parsha: String? = nil) {
            let lesson = CoreDataTestHelpers.seedLesson(in: context, name: name, area: area, sequence: sequence)
            lesson.id = Self.lessonIDs[name]
            lesson.parshaKey = parsha
        }
        add("Stamp game", "Math", "Operations")
        add("Long division", "Math", "operations ")
        add("Nouns", "Language", "Grammar")
        add("Initial notes", "Language", "Grammar")
        add("The flood", "History", "Early Humans", parsha: "noach")
        add("Noach", "Parsha", "Bereishit", parsha: "noach")
        if withRecords {
            for (id, first) in [(Self.maya, "Maya"), (Self.ben, "Ben")] {
                let student = CoreDataTestHelpers.seedStudent(in: context, firstName: first, lastName: "Test")
                student.id = UUID(uuidString: id)
            }
            let division = Self.lessonIDs["Long division"]?.uuidString ?? ""
            let row = NSEntityDescription.insertNewObject(forEntityName: "LessonPresentation", into: context)
            row.setValuesForKeys(["id": UUID(), "lessonID": division, "studentID": Self.maya, "stateRaw": "presented",
                                  "presentedAt": try CoreDataTestHelpers.day("2026-10-01")])
            let plan = CDLessonAssignment(context: context)
            plan.id = UUID()
            plan.lessonID = Self.lessonIDs["Nouns"]?.uuidString ?? ""
            plan.stateRaw = "scheduled"
            plan.scheduledFor = try CoreDataTestHelpers.day("2026-12-07")
            plan.studentIDs = [Self.maya, Self.ben]
        }
        #expect(CoreDataTestHelpers.save(context))
        return context
    }

    private var seeds: StrandRecordsPass.Seeds {
        StrandRecordsPass.Seeds(
            orders: [:],
            picks: [Self.maya: ["math|Math|Operations"], Self.ben: ["language|Language|Grammar"]],
            notALessons: [Self.lessonIDs["Initial notes"]?.uuidString ?? ""]
        )
    }

    /// A ledger as it was: the picks and the Not a lesson mark in key-value
    /// storage, plus a Not ready mark the pass doesn't touch.
    private func keyValueLedger() -> UpNextLedger {
        let ledger = UpNextLedger.inMemory()
        for (child, picks) in seeds.picks { ledger.write(UpNextLedger.strandsKeyPrefix + child, picks) }
        ledger.write(UpNextLedger.notALessonKey, seeds.notALessons.sorted())
        ledger.write(UpNextLedger.notReadyKey(Self.maya), [notReadyMark])
        return ledger
    }

    /// The same marks with the key-value picks and Not a lesson mark gone,
    /// so only what the pass made can stand in for them.
    private func recordsOnlyLedger() -> UpNextLedger {
        let ledger = UpNextLedger.inMemory()
        ledger.write(UpNextLedger.notReadyKey(Self.maya), [notReadyMark])
        return ledger
    }

    private var notReadyMark: String {
        "\(Self.lessonIDs["Stamp game"]?.uuidString ?? "")|2026-11-30"
    }

    @Test("The Step 3 pass, run twice and on a second device then deduplicated, keeps every record under census")
    func strandPassUnderCensus() throws {
        let context = try preStrandNotebook(withRecords: true)
        let before = LibraryCleanUp.census(in: context, ledger: keyValueLedger())
        #expect(before.rows.count { $0.kind == .strandPick } == 2)
        #expect(before.rows.contains { $0.kind == .lesson && $0.state == "note" })

        StrandRecordsPass.run(using: context, seeds: seeds)
        StrandRecordsPass.run(using: context, seeds: seeds)
        #expect(CoreDataTestHelpers.save(context))
        let second = try preStrandNotebook(withRecords: false)
        StrandRecordsPass.run(using: second, seeds: seeds)
        #expect(CoreDataTestHelpers.save(second))
        copyStrandRecords(from: second, into: context)
        #expect(CoreDataTestHelpers.save(context))
        DataCleanupService.deduplicateAllModels(
            using: context, scope: DeduplicationScope(insertedEntities: ["Strand", "StrandPick", "ParshaConnection"])
        )
        StrandService.mergeTwins(in: context)
        #expect(CoreDataTestHelpers.save(context))

        let after = LibraryCleanUp.census(in: context, ledger: recordsOnlyLedger())
        let outcome = LibraryCensusCompare.compare(before: before, after: after)
        #expect(outcome.isClean, "\(outcome.summary)")
        #expect(outcome.unchanged == before.rows.count)
        let floodID = try #require(Self.lessonIDs["The flood"])
        let flood = try #require(context.object(CDLesson.self, id: floodID))
        #expect(((flood.parshaConnections as? Set<CDParshaConnection>) ?? []).map(\.key) == ["noach"])
        #expect(try context.count(for: CDFetchRequest(CDStrandPick.self)) == 2)
    }

    @Test("Without the pass, the same compare reports the picks and the note mark as problems")
    func strandPassNegativeControl() throws {
        let context = try preStrandNotebook(withRecords: true)
        let before = LibraryCleanUp.census(in: context, ledger: keyValueLedger())
        let after = LibraryCleanUp.census(in: context, ledger: recordsOnlyLedger())
        let outcome = LibraryCensusCompare.compare(before: before, after: after)
        #expect(outcome.problems.contains { $0.kind == .missing && $0.detail.contains("strand pick") })
        #expect(outcome.problems.contains { $0.kind == .stateChanged })
    }

    /// The second device's strands, picks and connections arriving.
    private func copyStrandRecords(from source: NSManagedObjectContext, into target: NSManagedObjectContext) {
        for entity in ["Strand", "StrandPick", "ParshaConnection"] {
            for record in (try? source.fetch(NSFetchRequest<NSManagedObject>(entityName: entity))) ?? [] {
                let copy = NSEntityDescription.insertNewObject(forEntityName: entity, into: target)
                for name in record.entity.attributesByName.keys {
                    copy.setValue(record.value(forKey: name), forKey: name)
                }
                if record.entity.relationshipsByName["lesson"] != nil,
                   let lesson = record.value(forKey: "lesson") as? CDLesson, let id = lesson.id {
                    copy.setValue(target.object(CDLesson.self, id: id), forKey: "lesson")
                }
            }
        }
    }

    // MARK: - Rehearsal

    @Test("A rehearsal restores a backup into memory, merges and undoes there, and leaves the notebook alone")
    func rehearsalOnACopy() async throws {
        let fixture = try LibraryCleanUpFixture.make()
        let url = BackupTestUtil.tempBackupURL()
        defer { BackupTestUtil.cleanup(url) }
        try await BackupTestUtil.writeCurrentBackup(from: fixture.context, to: url)
        let notebook = fixture.census()
        let flagKey = UserDefaultsKeys.strandRecordsDone
        let flag = UserDefaults.standard.object(forKey: flagKey) as? Bool

        let outcome = try await LibraryRehearsal.rehearse(
            backupAt: url, pairs: [fixture.pair],
            marks: LibraryCleanUp.marks(in: fixture.context, ledger: fixture.ledger),
            model: try CoreDataStack.sharedModel(), notebook: notebook
        )

        // Every record but the kinds a backup doesn't bring back (old project plans, track steps) is in the copy.
        let notRestored = LibraryCensus.Kind.notRestored
        let copy = LibraryCensusCompare.compare(before: notebook.leavingOut(notRestored), after: outcome.copyBefore)
        #expect(copy.isClean, "the copy holds the notebook's records: \(copy.summary)")
        #expect(copy.unchanged == notebook.rows.count - outcome.notTried)
        #expect(outcome.copyMatchesNotebook == true)
        #expect(!outcome.copyBefore.rows.contains { notRestored.contains($0.kind) })
        #expect(outcome.notTried >= 3, "the fixture's project template and two week links")
        #expect(outcome.summary.contains("the copy couldn't try them"))
        #expect(outcome.merged.isClean, "\(outcome.merged.summary)")
        #expect(outcome.merged.movedAsPlanned > 0 && outcome.merged.lessonsRetired == 1)
        #expect(outcome.undone.isClean && outcome.undone.unchanged == outcome.copyBefore.rows.count)
        #expect(outcome.summary.contains("The notebook wasn't touched"))

        #expect(fixture.census().fingerprint == notebook.fingerprint, "the notebook is as it was")
        #expect(!fixture.retired.isRetired && !fixture.context.hasChanges)
        #expect(UserDefaults.standard.object(forKey: flagKey) as? Bool == flag, "no launch flag changed")
    }

    @Test("A rehearsal on a backup older than the notebook lists what differs, and still rehearses")
    func rehearsalOnAnOlderBackup() async throws {
        let fixture = try LibraryCleanUpFixture.make()
        let url = BackupTestUtil.tempBackupURL()
        defer { BackupTestUtil.cleanup(url) }
        try await BackupTestUtil.writeCurrentBackup(from: fixture.context, to: url)
        let later = fixture.insert("Note", ["lessonID": fixture.keptID, "body": "Written after the backup.",
                                            "createdAt": try LibraryCleanUpFixture.date("2026-12-01")]) as? CDNote
        later?.scope = .all
        #expect(CoreDataTestHelpers.save(fixture.context))

        let outcome = try await LibraryRehearsal.rehearse(
            backupAt: url, pairs: [fixture.pair],
            marks: LibraryCleanUp.marks(in: fixture.context, ledger: fixture.ledger),
            model: try CoreDataStack.sharedModel(), notebook: fixture.census()
        )

        #expect(outcome.copyMatchesNotebook == false)
        let missing = outcome.copyAgainstNotebook?.problems.filter { $0.kind == .missing } ?? []
        #expect(missing.count == 1, "only the note written after the backup")
        #expect(outcome.summary.contains("The copy differs from the notebook now in "))
        #expect(outcome.summary.contains("  - Missing: a note for the whole class on Long division"))
        #expect(outcome.isClean, "the merge and its undo are still checked on the copy as it is")
    }
}
