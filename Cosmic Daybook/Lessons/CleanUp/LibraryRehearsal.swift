//
//  LibraryRehearsal.swift
//  Cosmic Daybook
//
//  A batch of merges tried on a copy first (plan "Library clean-up,
//  safely", safeguard 4): a backup file restored into a throwaway in-memory
//  store, the merges run there one by one as `LibraryCleanUp.merge` runs
//  them, the censuses before and after compared, then every merge undone and
//  compared again. The notebook itself is never opened: the copy has its
//  own store, its own Up next ledger (seeded with the notebook's marks) and
//  its own folder for undo lists, all gone when the rehearsal ends. The
//  restore is records only (`BackupService.importRecordsOnly`): no
//  preferences, launch flags, photos or iCloud.
//

import CoreData
import Foundation

@MainActor
enum LibraryRehearsal {

    struct Outcome: Sendable {
        var backupName: String
        /// The copy's census before the merges.
        var copyBefore: LibraryCensus
        /// Each merge's plan, in the order run.
        var reports: [String]
        /// Before the merges against after them, with the planned mapping.
        var merged: LibraryCensusCompare.Outcome
        /// Before the merges against after every undo: all unchanged when the undo lists are exact.
        var undone: LibraryCensusCompare.Outcome
        /// The notebook now against the copy before the merges, leaving out
        /// the kinds a backup doesn't bring back
        /// (`LibraryCensus.Kind.notRestored`): nil when not asked. A backup
        /// older than the latest change differs, and so does a record a
        /// backup can't carry as it is (one with no date goes out dated
        /// now); neither is itself a problem for the rehearsal.
        var copyAgainstNotebook: LibraryCensusCompare.Outcome?
        /// The notebook's links of the kinds a backup doesn't bring back,
        /// which the copy couldn't try: 0 when not asked.
        var notTried = 0

        var copyMatchesNotebook: Bool? { copyAgainstNotebook?.isClean }
        var isClean: Bool { merged.isClean && undone.isClean }

        var summary: String {
            var lines = ["Rehearsed \(reports.count) merge(s) on a copy of \(backupName). The notebook wasn't touched."]
            if let copyAgainstNotebook {
                lines.append(copyAgainstNotebook.isClean
                    ? "The copy's records match the notebook's now."
                    : "The copy differs from the notebook now in \(copyAgainstNotebook.problems.count.formatted()) "
                        + "place(s), from changes made since the backup or records a backup can't carry as they "
                        + "are; the results below are for the copy as it is:")
                lines += copyAgainstNotebook.problems.prefix(10).map { "  - \($0.detail)" }
            }
            if notTried > 0 {
                lines.append("\(notTried.formatted()) link(s) from old project plans and track steps aren't brought "
                    + "back from a backup, so the copy couldn't try them; the real merge moves them too.")
            }
            lines.append("After the merges: " + merged.summary)
            lines.append("After undoing them: " + undone.summary)
            return lines.joined(separator: "\n")
        }
    }

    /// Rehearses `pairs` on a copy restored from the backup at `url`.
    /// `marks` are the notebook's Up next marks; `model` is the notebook's
    /// own model, so the copy's records are the same classes; `notebook`,
    /// the notebook's census now, to say whether the copy matches it.
    static func rehearse(
        backupAt url: URL, pairs: [LibraryCleanUp.Pair], marks: LibraryCensus.LedgerMarks,
        model: NSManagedObjectModel, notebook: LibraryCensus? = nil
    ) async throws -> Outcome {
        let decoded = try await BackupImporter.decodeArchive(at: url)
        if let photos = decoded.stagedPhotos { try? FileManager.default.removeItem(at: photos) }
        let envelope = BackupEnvelope(
            formatVersion: decoded.manifest.formatVersion, encrypted: decoded.encrypted,
            createdAt: decoded.manifest.createdAt, fileName: url.lastPathComponent,
            entityCounts: decoded.manifest.entityCounts
        )
        let source = BackupPayloadSource(decoded.payload, envelope: envelope, skipped: decoded.skippedEntityNames)
        let stack = try CoreDataStack(enableCloudKit: false, inMemory: true, managedObjectModel: model)
        let context = stack.viewContext
        try BackupService().importRecordsOnly(from: source, into: context)
        return try rehearse(pairs, in: context, marks: marks, backupName: url.lastPathComponent, notebook: notebook)
    }

    /// The merges and their undo in `context`, a copy already filled.
    static func rehearse(
        _ pairs: [LibraryCleanUp.Pair], in context: NSManagedObjectContext, marks: LibraryCensus.LedgerMarks,
        backupName: String, notebook: LibraryCensus? = nil
    ) throws -> Outcome {
        let ledger = UpNextLedger.inMemory()
        seed(ledger, with: marks)
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LibraryRehearsal-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = LibraryCleanUpFiles(folder: folder)

        let before = LibraryCleanUp.census(in: context, ledger: ledger)
        var reports: [String] = []
        var undoFiles: [URL] = []
        for pair in pairs {
            let (plan, undoFile) = try LibraryCleanUp.merge(
                pair, in: context, ledger: ledger, files: files, backupName: backupName
            )
            reports.append(plan.report)
            undoFiles.append(undoFile)
        }
        let after = LibraryCleanUp.census(in: context, ledger: ledger)
        let mapping = Dictionary(pairs.map { ($0.retired, $0.kept) }, uniquingKeysWith: { first, _ in first })
        let merged = LibraryCensusCompare.compare(before: before, after: after, mapping: mapping)

        for file in undoFiles.reversed() {
            let list = try files.load(LessonMergeService.UndoList.self, named: file.lastPathComponent)
            _ = try LibraryCleanUp.undo(list, in: context, ledger: ledger)
        }
        let back = LibraryCleanUp.census(in: context, ledger: ledger)
        let notRestored = LibraryCensus.Kind.notRestored
        return Outcome(
            backupName: backupName, copyBefore: before, reports: reports, merged: merged,
            undone: LibraryCensusCompare.compare(before: before, after: back),
            copyAgainstNotebook: notebook.map {
                LibraryCensusCompare.compare(before: $0.leavingOut(notRestored), after: before.leavingOut(notRestored))
            },
            notTried: notebook?.rows.count { notRestored.contains($0.kind) } ?? 0
        )
    }

    /// The copy's ledger holds the notebook's lesson marks. Its strand picks
    /// are the copy's own records.
    private static func seed(_ ledger: UpNextLedger, with marks: LibraryCensus.LedgerMarks) {
        for (child, entries) in marks.notReady { ledger.write(UpNextLedger.notReadyKey(child), entries) }
        ledger.write(UpNextLedger.heldKey, marks.held)
        ledger.write(UpNextLedger.postponedKey, marks.postponed)
        ledger.write(UpNextLedger.notALessonKey, marks.notALesson.sorted())
    }
}

extension BackupService {
    /// A backup's records alone, merged into `context` and saved: no
    /// preferences, no launch repairs forgotten, no photos, no screens told,
    /// no iCloud wait. For a rehearsal in a throwaway in-memory store
    /// (`LibraryRehearsal`); never the notebook's own context, which
    /// restores through `importRows`.
    func importRecordsOnly(from source: any BackupRestoreSource, into context: NSManagedObjectContext) throws {
        do {
            // Merge mode never clears, so the router it is handed is told nothing.
            _ = try importEverything(
                from: source, into: context, mode: .merge, appRouter: AppRouter(), progress: { _, _ in }
            )
            BackupRestoreScope.assignInsertsToPrivateStore(in: context)
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}
