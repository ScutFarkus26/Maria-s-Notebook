//
//  LibraryCleanUp.swift
//  Cosmic Daybook
//
//  The library clean-up's steps as the app (and its MCP tools) run them on
//  the main actor (plan "Library clean-up, safely"): a census with the Up
//  next ledger's marks, a merge that saves once and keeps an undo list on
//  disk first, and the undo. Every step reads or writes through
//  `LibraryCensus`, `LessonMergeService` and `UpNextLedger`.
//
//  Order of a merge: plan, apply, write the undo list, save, then move the
//  ledger's marks. A save that fails is rolled back and its undo list
//  deleted, so no list names a merge that never happened. The ledger is
//  moved only after the save, so a failed merge leaves it as it was.
//

import CoreData
import Foundation

@MainActor
enum LibraryCleanUp {

    /// The census of `context` with `ledger`'s marks.
    static func census(in context: NSManagedObjectContext, ledger: UpNextLedger) -> LibraryCensus {
        LibraryCensus.take(in: context, marks: marks(in: context, ledger: ledger))
    }

    /// The ledger's lesson marks, its records in `context` (schema 27) read with it.
    static func marks(in context: NSManagedObjectContext, ledger: UpNextLedger) -> LibraryCensus.LedgerMarks {
        ledger.withRecords(in: context).lessonMarks(childIDs: childIDs(in: context), in: context)
    }

    /// Every child in the notebook, departed ones too, by the id the ledger keys her by.
    static func childIDs(in context: NSManagedObjectContext) -> [String] {
        context.safeFetch(CDFetchRequest(CDStudent.self)).filter { !$0.isDeleted }.compactMap { $0.id?.uuidString }
    }

    /// What merging `retired` into `kept` would do. Changes nothing.
    static func plan(
        retired: String, kept: String, in context: NSManagedObjectContext, ledger: UpNextLedger
    ) throws -> LessonMergeService.Plan {
        try LessonMergeService.plan(
            retired: retired, kept: kept, in: context, marks: marks(in: context, ledger: ledger)
        )
    }

    /// One lesson to merge into another, by id.
    struct Pair: Codable, Sendable, Equatable {
        var retired: String
        var kept: String
    }

    /// Merges `pair.retired` into `pair.kept`: one save, the undo list
    /// written to `files` before it. Returns the plan carried out and the
    /// undo list's file.
    static func merge(
        _ pair: Pair, in context: NSManagedObjectContext, ledger: UpNextLedger,
        files: LibraryCleanUpFiles, backupName: String?
    ) throws -> (plan: LessonMergeService.Plan, undoFile: URL) {
        guard !context.hasChanges else { throw LessonMergeService.MergeError.unsavedEdits }
        let now = Date()
        let plan = try plan(retired: pair.retired, kept: pair.kept, in: context, ledger: ledger)
        let undoFile: URL
        do {
            let changes = try LessonMergeService.apply(plan, in: context)
            let list = LessonMergeService.UndoList(
                madeAt: BackupDateCoding.string(from: now), retiredID: plan.retiredID, keptID: plan.keptID,
                retiredLabel: plan.retiredLabel, keptLabel: plan.keptLabel, backupName: backupName,
                changes: changes, ledgerChanges: plan.ledgerChanges,
                madeStrandID: plan.makesRetiredStrand ? currentStrandID(of: plan.retiredID, in: context) : nil
            )
            undoFile = try files.save(list, as: LibraryCleanUpFiles.undoName(retiredLabel: plan.retiredLabel, at: now))
            do {
                try context.save()
            } catch {
                try? FileManager.default.removeItem(at: undoFile)
                throw error
            }
        } catch {
            context.rollback()
            throw error
        }
        applyMarks(plan.ledgerChanges, reversed: false, ledger: ledger, in: context)
        return (plan, undoFile)
    }

    /// Puts back what the undo list says: one save, then the ledger's marks.
    static func undo(
        _ list: LessonMergeService.UndoList, in context: NSManagedObjectContext, ledger: UpNextLedger
    ) throws -> LessonMergeService.UndoOutcome {
        guard !context.hasChanges else { throw LessonMergeService.MergeError.unsavedEdits }
        let outcome = LessonMergeService.undo(list, in: context)
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        applyMarks(list.ledgerChanges, reversed: true, ledger: ledger, in: context)
        return outcome
    }

    /// The merge's changes to the ledger's marks, after its save, and their
    /// records saved too. A failed save leaves the key-value marks, which
    /// still read the same.
    private static func applyMarks(
        _ changes: [LessonMergeService.LedgerChange], reversed: Bool, ledger: UpNextLedger,
        in context: NSManagedObjectContext
    ) {
        ledger.withRecords(in: context).apply(changes, reversed: reversed)
        if context.hasChanges, !context.safeSave() { context.rollback() }
    }

    private static func currentStrandID(of lessonID: String, in context: NSManagedObjectContext) -> String? {
        guard let uuid = UUID(uuidString: lessonID) else { return nil }
        return context.object(CDLesson.self, id: uuid)?.strandID
    }

    // MARK: - Backups

    /// How recent a backup a real merge needs.
    nonisolated static let backupWindow: TimeInterval = 60 * 60

    /// Whether a backup made at `last` is recent enough for a real merge.
    nonisolated static func hasRecentBackup(_ last: Date?, now: Date = Date()) -> Bool {
        guard let last else { return false }
        return last <= now.addingTimeInterval(60) && now.timeIntervalSince(last) <= backupWindow
    }
}

/// The folder census files and undo lists are kept in:
/// `Documents/Backups/Library clean-up/` in the app's own container, never
/// the backups folder the guide may have chosen elsewhere (which needs its
/// own permission to write to). Names only: a file name with a folder in it
/// is refused.
nonisolated struct LibraryCleanUpFiles: Sendable {
    let folder: URL

    static let folderName = "Library clean-up"

    static func standard() throws -> LibraryCleanUpFiles {
        let documents = try FileManager.default.url(
            for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        return LibraryCleanUpFiles(
            folder: documents.appendingPathComponent("Backups", isDirectory: true)
                .appendingPathComponent(folderName, isDirectory: true)
        )
    }

    enum FileError: LocalizedError {
        case badName(String)
        case missing(String)
        case unreadable(String)

        var errorDescription: String? {
            switch self {
            case .badName(let name):
                "\"\(name)\" isn't a file name this can use. Give a plain name ending in .json, with no folders."
            case .missing(let name): "There's no file called \"\(name)\" in the library clean-up folder."
            case .unreadable(let name): "\"\(name)\" couldn't be read as the kind of file expected here."
            }
        }
    }

    func url(for name: String) throws -> URL {
        let trimmed = name.trimmed()
        guard !trimmed.isEmpty, !trimmed.contains("/"), !trimmed.contains(":"), !trimmed.hasPrefix("."),
              trimmed.lowercased().hasSuffix(".json") else { throw FileError.badName(name) }
        return folder.appendingPathComponent(trimmed, isDirectory: false)
    }

    @discardableResult
    func save<T: Encodable>(_ value: T, as name: String) throws -> URL {
        let url = try url(for: name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(value).write(to: url, options: .atomic)
        return url
    }

    func load<T: Decodable>(_ type: T.Type, named name: String) throws -> T {
        let url = try url(for: name)
        guard FileManager.default.fileExists(atPath: url.path) else { throw FileError.missing(name) }
        do {
            return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
        } catch {
            throw FileError.unreadable(name)
        }
    }

    /// "Census-2026-12-04-0930.json" style names, by the minute and second.
    static func stamp(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d-%02d-%02d-%02d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0,
                      parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
    }

    static func censusName(at date: Date) -> String { "Census-\(stamp(date)).json" }

    static func undoName(retiredLabel: String, at date: Date) -> String {
        let word = retiredLabel.prefix { $0.isLetter || $0.isNumber || $0 == " " }
            .split(separator: " ").prefix(4).joined(separator: "-")
        return "MergeUndo-\(stamp(date))\(word.isEmpty ? "" : "-" + word).json"
    }
}
