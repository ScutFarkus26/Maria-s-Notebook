import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The library clean-up's census, merge and undo (plan "Library clean-up,
/// safely") on `LibraryCleanUpFixture`'s duplicate pair: the census counts
/// every kind of record, a dry run changes nothing, a real merge compares as
/// moved as planned and nothing else, and its undo list puts the census back
/// exactly. Never the real notebook.
@Suite("Library clean-up: census, merge and undo")
@MainActor
struct LessonMergeServiceTests {

    private func scratchFiles() -> LibraryCleanUpFiles {
        LibraryCleanUpFiles(folder: FileManager.default.temporaryDirectory
            .appendingPathComponent("LessonMergeServiceTests-\(UUID().uuidString)", isDirectory: true))
    }

    private func merge(_ fixture: LibraryCleanUpFixture, files: LibraryCleanUpFiles)
    throws -> (plan: LessonMergeService.Plan, undoFile: URL) {
        try LibraryCleanUp.merge(fixture.pair, in: fixture.context, ledger: fixture.ledger, files: files,
                                 backupName: "AutoBackup-test.cdbackup")
    }

    // MARK: - Census

    @Test("The census counts every kind of record on the retired twin, and the same notebook twice matches")
    func censusCoversEveryKind() throws {
        let fixture = try LibraryCleanUpFixture.make()
        let census = fixture.census()
        let retired = LibraryCensus.normalized(fixture.retiredID)

        let kinds = Set(census.rows.filter { $0.lessonID == retired }.map(\.kind))
        #expect(kinds == Set(LibraryCensus.Kind.allCases).subtracting([.forwarding, .strandPick]),
                "every kind but a merged lesson's forward and a strand pick, which name no lesson")
        #expect(census.rows.contains { $0.kind == .strandPick && $0.childIDs == [LibraryCleanUpFixture.maya] })
        #expect(census.rows.contains { $0.kind == .presentation && $0.lessonID == retired
            && $0.childIDs == [LibraryCleanUpFixture.ben] }, "a lesson id stored in lower case still counts")
        #expect(census.rows.contains { $0.kind == .note && $0.childIDs == [LibraryCensus.wholeClass] })
        #expect(census.totalsByChild[LibraryCleanUpFixture.maya]?["presentation"] == 2)
        #expect(census.totalsByChild[LibraryCleanUpFixture.ben]?["workCheckIn"] == 2, "a check-in is its work's")
        #expect(census.childNames[LibraryCleanUpFixture.maya] == "Maya S")

        #expect(fixture.census().fingerprint == census.fingerprint)
        let decoded = try JSONDecoder().decode(LibraryCensus.self, from: JSONEncoder().encode(census))
        #expect(decoded == census)
        #expect(census.summary.contains("records point at lessons"))
    }

    // MARK: - Dry run

    @Test("A dry run lists what would move, child by child, and changes nothing")
    func dryRunChangesNothing() throws {
        let fixture = try LibraryCleanUpFixture.make()
        let before = fixture.census()

        let plan = try LibraryCleanUp.plan(
            retired: fixture.retiredID, kept: fixture.keptID, in: fixture.context, ledger: fixture.ledger
        )

        #expect(!fixture.context.hasChanges)
        #expect(fixture.census().fingerprint == before.fingerprint)
        let retired = LibraryCensus.normalized(fixture.retiredID)
        #expect(plan.moving.count == before.rows.count { $0.lessonID == retired && $0.kind != .lesson })
        let report = plan.report
        #expect(report.contains("- Maya S: "))
        #expect(report.contains("- Ben A: "))
        #expect(report.contains("- Cleo P: "))
        #expect(report.contains("- the whole class: 1 note"))
        #expect(report.contains("Also has presentation records, Up next Not ready marks on the kept lesson; "
            + "both are kept"))
        #expect(report.contains("1 link(s) from the kept lesson to the retired one are dropped"))
        #expect(plan.notes.contains { $0.contains("album page") })
        #expect(plan.notes.contains { $0.contains("main file") })
        #expect(plan.notes.contains { $0.hasPrefix("Ben A:") && $0.contains("marks the entry given") },
                "Ben was given the lesson, so his planned entry is promoted at the next launch")
        #expect(plan.makesRetiredStrand)
    }

    @Test("A merge is refused for the same lesson, a retired or note lesson, a technique link or an old parsha key")
    func refusals() throws {
        let fixture = try LibraryCleanUpFixture.make()
        let (context, ledger) = (fixture.context, fixture.ledger)
        func refusal(_ retired: String, _ kept: String) -> LessonMergeService.MergeError? {
            do {
                _ = try LibraryCleanUp.plan(retired: retired, kept: kept, in: context, ledger: ledger)
                return nil
            } catch {
                return error as? LessonMergeService.MergeError
            }
        }
        #expect(refusal(fixture.retiredID, fixture.retiredID) == .sameLesson)
        let missing = UUID().uuidString
        #expect(refusal(missing, fixture.keptID) == .notFound(missing))
        let technique = fixture.technique.id?.uuidString ?? ""
        #expect(refusal(technique, fixture.keptID) == .drawsFromAnother("Flood picture"))

        fixture.other.isTeacherNote = true
        #expect(refusal(fixture.retiredID, fixture.other.id?.uuidString ?? "") == .keptIsNote("Checking division"))
        fixture.other.isTeacherNote = false

        let connections = (fixture.retired.parshaConnections as? Set<CDParshaConnection>) ?? []
        for connection in connections { context.delete(connection) }
        #expect(refusal(fixture.retiredID, fixture.keptID) == .parshaTieNotMade("Long division"))
        context.rollback()

        _ = try merge(fixture, files: scratchFiles())
        #expect(refusal(fixture.retiredID, fixture.other.id?.uuidString ?? "") == .alreadyRetired("Long division"))
        #expect(refusal(fixture.other.id?.uuidString ?? "", fixture.retiredID) == .keptRetired("Long division"))

        fixture.other.name = "Edited, not saved"
        #expect(throws: LessonMergeService.MergeError.unsavedEdits) {
            try LibraryCleanUp.merge(
                LibraryCleanUp.Pair(retired: fixture.other.id?.uuidString ?? "", kept: fixture.keptID),
                in: context, ledger: ledger, files: scratchFiles(), backupName: nil
            )
        }
    }

    // MARK: - The real run

    @Test("A real merge moves every record as planned and nothing else, and keeps the retired twin hidden")
    func mergeMovesAsPlanned() throws {
        let fixture = try LibraryCleanUpFixture.make()
        let before = fixture.census()
        let files = scratchFiles()

        let (plan, undoFile) = try merge(fixture, files: files)

        #expect(!fixture.context.hasChanges, "saved once")
        let after = fixture.census()
        let outcome = LibraryCensusCompare.compare(
            before: before, after: after, mapping: [fixture.retiredID: fixture.keptID]
        )
        #expect(outcome.isClean, "\(outcome.summary)")
        #expect(outcome.movedAsPlanned == plan.moving.count - 4)
        #expect(outcome.joinedOrDropped == 4,
                "the kept twin's own link dropped; a lesson list, a story and Maya's Not ready marks named both")
        #expect(outcome.lessonsRetired == 1)
        #expect(outcome.unchanged + outcome.movedAsPlanned + outcome.joinedOrDropped + outcome.lessonsRetired
                == before.rows.count)
        #expect(outcome.summary.hasPrefix("All \(before.rows.count) records accounted for"))
        try expectRetiredAndHandedOver(fixture, files: files, undoFile: undoFile)
    }

    /// The retired twin's own fields, Up next's marks and the undo list after `mergeMovesAsPlanned`'s merge.
    private func expectRetiredAndHandedOver(_ fixture: LibraryCleanUpFixture, files: LibraryCleanUpFiles,
                                            undoFile: URL) throws {
        let retired = fixture.retired
        #expect(retired.isRetired && !retired.isGivable && !retired.isDeleted)
        #expect(retired.derivedFromLessonID == fixture.keptID)
        #expect(LessonRetirement.destination(of: retired) === fixture.kept)
        #expect(retired.parshaKey == nil, "its tie went with the connection")
        #expect(retired.strandID == StrandService.strand(id: retired.strandID, in: fixture.context)?.id?.uuidString)
        #expect(fixture.kept.albumID == "math-album" && fixture.kept.albumPageIndex == 12)
        #expect(fixture.kept.primaryAttachmentID == retired.primaryAttachmentID)
        #expect(fixture.kept.prerequisiteLessonIDs == fixture.other.id?.uuidString, "its link to itself dropped")

        let maya = fixture.ledger.read(UpNextLedger.notReadyKey(LibraryCleanUpFixture.maya))
        #expect(maya == ["\(fixture.keptID)|\(LibraryCleanUpFixture.day)"])
        #expect(fixture.ledger.read(UpNextLedger.heldKey)
                == ["\(LibraryCleanUpFixture.day)#\(LibraryCleanUpFixture.ben)|\(fixture.keptID)"])

        let list = try files.load(LessonMergeService.UndoList.self, named: undoFile.lastPathComponent)
        #expect(list.backupName == "AutoBackup-test.cdbackup")
        #expect(list.retiredID == fixture.retiredID && list.keptID == fixture.keptID)
        #expect(list.madeStrandID == retired.strandID)
    }

    @Test("The retired twin is out of the library, pickers and name lookups; its old link opens the kept one")
    func retiredIsHiddenAndForwards() throws {
        let fixture = try LibraryCleanUpFixture.make()
        _ = try merge(fixture, files: scratchFiles())
        let context = fixture.context

        let givable = CDFetchRequest(CDLesson.self)
        givable.predicate = CDLesson.givablePredicate
        #expect(!context.safeFetch(givable).contains { $0.objectID == fixture.retired.objectID })
        let curriculum = MCPNotebookTools.allCurriculumLessons(in: context)
        #expect(!curriculum.contains { $0.objectID == fixture.retired.objectID })
        #expect(!LessonRepository.participatesInNameUniqueness(fixture.retired))
        #expect(SearchIndexService.entry(for: fixture.retired) == nil, "search finds the kept twin instead")
        #expect(SearchIndexService.entry(for: fixture.kept) != nil)
        for (area, text) in [("Math", ""), (nil, "Long division")] {
            let shown = LessonsViewModel().filteredLessons(
                viewContext: context, sourceFilter: nil, personalKindFilter: nil, searchText: text,
                selectedArea: area, selectedSequence: nil
            )
            #expect(shown.contains(fixture.kept) && !shown.contains(fixture.retired), "the library screen")
        }

        let retiredUUID = try #require(fixture.retired.id)
        guard case .handoff(.lesson(let opened))? = NotebookLink.landing(for: .lesson(retiredUUID), in: context)
        else { Issue.record("The old link opened nothing"); return }
        #expect(opened == fixture.kept.id)

        let reserved = try #require(StrandService.strand(id: fixture.retired.strandID, in: context))
        #expect(throws: StrandService.RenameError.reserved) { try StrandService.rename(reserved, to: "Anything") }
        let operations = try #require(StrandService.strand(id: fixture.kept.strandID, in: context))
        #expect(throws: StrandService.RenameError.reserved) {
            try StrandService.rename(operations, to: LessonRetirement.strandName)
        }
    }

    // MARK: - Undo

    @Test("Undo puts every record back: the census matches the one before the merge exactly")
    func undoRoundTrip() throws {
        let fixture = try LibraryCleanUpFixture.make()
        let before = fixture.census()
        let files = scratchFiles()
        let (_, undoFile) = try merge(fixture, files: files)
        let madeStrand = fixture.retired.strandID

        let list = try files.load(LessonMergeService.UndoList.self, named: undoFile.lastPathComponent)
        let outcome = try LibraryCleanUp.undo(list, in: fixture.context, ledger: fixture.ledger)

        #expect(outcome.leftAsTheyAre.isEmpty)
        #expect(outcome.putBack == list.changes.count)
        #expect(!fixture.context.hasChanges)
        let back = fixture.census()
        #expect(back.fingerprint == before.fingerprint)
        let compared = LibraryCensusCompare.compare(before: before, after: back)
        #expect(compared.isClean && compared.unchanged == before.rows.count, "\(compared.summary)")
        #expect(!fixture.retired.isRetired)
        #expect(fixture.retired.parshaKey == "noach")
        #expect(fixture.kept.albumID == nil)
        #expect(StrandService.strand(id: madeStrand, in: fixture.context) == nil, "the strand the merge made goes")

        let again = try LibraryCleanUp.undo(list, in: fixture.context, ledger: fixture.ledger)
        #expect(again.putBack == 0, "a second undo changes nothing")
        #expect(fixture.census().fingerprint == before.fingerprint)
    }

    @Test("Undo leaves a record changed since the merge as it is, and says so")
    func undoLeavesLaterChanges() throws {
        let fixture = try LibraryCleanUpFixture.make()
        let files = scratchFiles()
        let (_, undoFile) = try merge(fixture, files: files)
        fixture.other.parentStoryID = nil
        #expect(CoreDataTestHelpers.save(fixture.context))

        let list = try files.load(LessonMergeService.UndoList.self, named: undoFile.lastPathComponent)
        let outcome = try LibraryCleanUp.undo(list, in: fixture.context, ledger: fixture.ledger)

        #expect(outcome.leftAsTheyAre.map(\.field) == ["parentStoryID"])
        #expect(fixture.other.parentStoryID == nil)
        #expect(!fixture.retired.isRetired)
    }
}
