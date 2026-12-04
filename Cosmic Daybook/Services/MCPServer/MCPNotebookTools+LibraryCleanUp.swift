//
//  MCPNotebookTools+LibraryCleanUp.swift
//  Cosmic Daybook
//
//  The library clean-up's tools (plan "Library clean-up, safely"):
//  `library_census` counts every record that points at a lesson,
//  `compare_census` checks two censuses against the planned merges,
//  `merge_lessons` merges one duplicate lesson into its twin (a dry run
//  unless told otherwise), `undo_merge` puts a merge back from its undo
//  list, and `rehearse_merge` tries a batch on a copy restored from the
//  latest backup, in memory. Census files and undo lists live in the app's
//  own Documents › Backups › Library clean-up folder and are named, never
//  given as paths. Every write goes through `LibraryCleanUp`.
//

import CoreData
import Foundation

extension MCPNotebookTools {

    static func libraryCleanUpTools(
        context: @escaping MCPContextProvider, dependencies: @escaping MCPDependenciesProvider
    ) -> [MCPToolDefinition] {
        [
            libraryCensusTool(context: context),
            compareCensusTool(context: context),
            mergeLessonsTool(context: context, dependencies: dependencies),
            undoMergeTool(context: context),
            rehearseMergeTool(context: context, dependencies: dependencies)
        ]
    }

    private static let cleanUpFolderLabel = "Documents › Backups › Library clean-up"

    private static let pairSchema: JSONValue = [
        "type": "array",
        "items": [
            "type": "object",
            "properties": [
                "retired": ["type": "string", "description": "The lesson id merged away"],
                "kept": ["type": "string", "description": "The lesson id it was merged into"]
            ],
            "required": ["retired", "kept"]
        ]
    ]

    // MARK: - library_census

    static func libraryCensusTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "library_census",
            title: "Library Census",
            description: "Count every record that points at a lesson — the children's presentations, plans, "
                + "works and check-ins, notes, year-plan entries, recall checks and planning suggestions; lesson "
                + "files, sample works and parsha ties; links between lessons and from stories, resources, "
                + "projects and Going Out; and Up next's marks — to check a library clean-up. Changes nothing. "
                + "save_as keeps the census as a file (a name ending .json) in \(cleanUpFolderLabel), for "
                + "compare_census. Returns the counts and a fingerprint two identical censuses share.",
            inputSchema: [
                "type": "object",
                "properties": [
                    "save_as": ["type": "string", "description": "A file name ending .json, e.g. \"Before.json\""]
                ]
            ],
            annotations: .readOnly,
            handler: { arguments in
                let census = LibraryCleanUp.census(in: context(), ledger: .synced)
                var lines = [census.summary, "Fingerprint: \(census.fingerprint)"]
                if let name = nonEmpty(arguments["save_as"]?.stringValue) {
                    try cleanUpFiles().save(census, as: name)
                    lines.append("Saved as \(name) in \(cleanUpFolderLabel).")
                }
                lines.append("Left out: " + census.skipped.map { "\($0.what) (\($0.reason))" }
                    .joined(separator: "; ") + ".")
                return lines.joined(separator: "\n")
            }
        )
    }

    // MARK: - compare_census

    static func compareCensusTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "compare_census",
            title: "Compare Census",
            description: "Check a census taken before a library clean-up against one taken after: every record "
                + "must be there, unchanged or moved to the lesson a merge planned, with the same children, "
                + "date and state, and each child's totals must match. before and after: census files saved by "
                + "library_census; after may be \"now\" for a census taken now. merged: the merges made "
                + "between them (retired → kept lesson ids). Changes nothing. Returns \"All N records accounted "
                + "for\" or each problem in plain words.",
            inputSchema: [
                "type": "object",
                "properties": [
                    "before": ["type": "string", "description": "The census file taken before"],
                    "after": ["type": "string", "description": "The census file taken after, or \"now\""],
                    "merged": pairSchema
                ],
                "required": ["before", "after"]
            ],
            annotations: .readOnly,
            handler: { arguments in
                let files = try cleanUpFiles()
                let before = try files.load(LibraryCensus.self, named: try requireString(arguments, "before"))
                let afterName = try requireString(arguments, "after")
                let after = afterName.trimmed().lowercased() == "now"
                    ? LibraryCleanUp.census(in: context(), ledger: .synced)
                    : try files.load(LibraryCensus.self, named: afterName)
                let mapping = Dictionary(try pairs(arguments).map { ($0.retired, $0.kept) },
                                         uniquingKeysWith: { first, _ in first })
                return LibraryCensusCompare.compare(before: before, after: after, mapping: mapping).summary
            }
        )
    }

    // MARK: - merge_lessons

    static func mergeLessonsTool(
        context: @escaping MCPContextProvider, dependencies: @escaping MCPDependenciesProvider
    ) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "merge_lessons",
            title: "Merge Lessons",
            description: "Merge a duplicate lesson (retired) into its twin (kept) without losing a child's "
                + "record: everything that points at retired moves to kept, a child with records on both keeps "
                + "both, and retired is kept, hidden from the library, pickers and Up next, with its old links "
                + "opening kept. dry_run (default true) lists child by child what would move and changes "
                + "nothing. A real run (dry_run: false) needs a backup made on this device in the last hour "
                + "(create_backup), saves once, and writes an undo list to \(cleanUpFolderLabel) for "
                + "undo_merge. Give lesson ids as find_lessons shows them.",
            inputSchema: [
                "type": "object",
                "properties": [
                    "retired": ["type": "string", "description": "The lesson id to merge away"],
                    "kept": ["type": "string", "description": "The lesson id to keep"],
                    "dry_run": ["type": "boolean", "description": "true (the default) changes nothing"]
                ],
                "required": ["retired", "kept"]
            ],
            annotations: .destructive,
            handler: { arguments in
                let pair = LibraryCleanUp.Pair(
                    retired: try requireString(arguments, "retired"), kept: try requireString(arguments, "kept")
                )
                let modelContext = context()
                guard arguments["dry_run"]?.boolValue == false else {
                    let plan = try cleanUpStep {
                        try LibraryCleanUp.plan(
                            retired: pair.retired, kept: pair.kept, in: modelContext, ledger: .synced
                        )
                    }
                    return "Dry run: nothing was changed.\n" + plan.report
                }
                let backup = try recentBackupName(dependencies)
                let (plan, undoFile) = try cleanUpStep {
                    try LibraryCleanUp.merge(
                        pair, in: modelContext, ledger: .synced, files: try cleanUpFiles(), backupName: backup
                    )
                }
                return "Merged and saved.\n" + plan.report + "\nUndo list: \(undoFile.lastPathComponent) in "
                    + "\(cleanUpFolderLabel); undo_merge with that name puts it all back."
            }
        )
    }

    /// The latest backup's file name, when this device made one within the
    /// hour; else the merge is refused.
    private static func recentBackupName(_ dependencies: MCPDependenciesProvider) throws -> String? {
        guard let manager = dependencies()?.autoBackupManager else {
            throw MCPToolError("The app is still starting; try again in a moment.")
        }
        guard LibraryCleanUp.hasRecentBackup(manager.lastBackupOnThisDevice) else {
            throw MCPToolError("No backup was made on this device in the last hour. Make one with create_backup, "
                + "then merge.")
        }
        if case .success(_, let url) = manager.lastBackupResult { return url.lastPathComponent }
        return nil
    }

    // MARK: - undo_merge

    static func undoMergeTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "undo_merge",
            title: "Undo Merge",
            description: "Put back a merge merge_lessons made, from the undo list it wrote (a file name in "
                + "\(cleanUpFolderLabel)): every record goes back to the lesson it pointed at, the retired "
                + "lesson comes back into the library, and Up next's marks return. A record changed since the "
                + "merge is left as it is now and listed. Saves once; running it again changes nothing more.",
            inputSchema: [
                "type": "object",
                "properties": ["undo_list": ["type": "string", "description": "The undo list's file name"]],
                "required": ["undo_list"]
            ],
            annotations: .idempotentWrite,
            handler: { arguments in
                let list = try cleanUpFiles().load(
                    LessonMergeService.UndoList.self, named: try requireString(arguments, "undo_list")
                )
                let outcome = try cleanUpStep { try LibraryCleanUp.undo(list, in: context(), ledger: .synced) }
                var lines = ["Put back \(outcome.putBack.formatted()) change(s): \(list.retiredLabel) is back "
                    + "in the library and its records point at it again."]
                if !outcome.leftAsTheyAre.isEmpty {
                    lines.append("\(outcome.leftAsTheyAre.count.formatted()) change(s) were left as they are now, "
                        + "because the record changed since the merge or is gone: "
                        + outcome.leftAsTheyAre.prefix(20).map { "\($0.entity) \($0.field)" }.joined(separator: ", ")
                        + ".")
                }
                return lines.joined(separator: "\n")
            }
        )
    }

    // MARK: - rehearse_merge

    static func rehearseMergeTool(
        context: @escaping MCPContextProvider, dependencies: @escaping MCPDependenciesProvider
    ) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "rehearse_merge",
            title: "Rehearse Merges",
            description: "Try a batch of merges on a copy first: the latest backup made on this device is "
                + "restored into memory, the merges run there in order, the censuses before and after are "
                + "compared, then every merge is undone and compared again. The notebook isn't touched. "
                + "merged: the merges (retired → kept lesson ids). Make a backup with create_backup first.",
            inputSchema: [
                "type": "object",
                "properties": ["merged": pairSchema],
                "required": ["merged"]
            ],
            annotations: .readOnly,
            handler: { arguments in
                let pairs = try pairs(arguments)
                guard !pairs.isEmpty else { throw MCPToolError("Give at least one merge to rehearse.") }
                guard case .success(_, let url)? = dependencies()?.autoBackupManager.lastBackupResult else {
                    throw MCPToolError("There's no backup from this session to rehearse on. Make one with "
                        + "create_backup, then rehearse.")
                }
                let modelContext = context()
                guard let model = modelContext.persistentStoreCoordinator?.managedObjectModel else {
                    throw MCPToolError("The notebook isn't open yet; try again in a moment.")
                }
                let folder = BackupDestination.resolveBookmarkedFolder()
                let scoped = folder?.startAccessingSecurityScopedResource() ?? false
                defer { if scoped { folder?.stopAccessingSecurityScopedResource() } }
                let outcome = try await LibraryRehearsal.rehearse(
                    backupAt: url, pairs: pairs, marks: LibraryCleanUp.marks(in: modelContext, ledger: .synced),
                    model: model, notebook: LibraryCleanUp.census(in: modelContext, ledger: .synced)
                )
                return outcome.summary + "\n\n" + outcome.reports.joined(separator: "\n\n")
            }
        )
    }

    // MARK: - Helpers

    private static func cleanUpFiles() throws -> LibraryCleanUpFiles {
        do {
            return try LibraryCleanUpFiles.standard()
        } catch {
            throw MCPToolError("The Library clean-up folder couldn't be opened.", underlying: error)
        }
    }

    /// `merged` as pairs of lesson ids.
    private static func pairs(_ arguments: [String: JSONValue]) throws -> [LibraryCleanUp.Pair] {
        try (arguments["merged"]?.arrayValue ?? []).map { item in
            guard let object = item.objectValue, let retired = nonEmpty(object["retired"]?.stringValue),
                  let kept = nonEmpty(object["kept"]?.stringValue) else {
                throw MCPToolError("Each merge needs a retired and a kept lesson id.")
            }
            return LibraryCleanUp.Pair(retired: retired, kept: kept)
        }
    }

    /// A clean-up step whose own errors are already plain.
    private static func cleanUpStep<T>(_ step: () throws -> T) throws -> T {
        do {
            return try step()
        } catch let error as LessonMergeService.MergeError {
            throw MCPToolError(error.errorDescription ?? "The merge couldn't be done.")
        } catch let error as LibraryCleanUpFiles.FileError {
            throw MCPToolError(error.errorDescription ?? "The file couldn't be used.")
        } catch let error as MCPToolError {
            throw error
        } catch {
            throw MCPToolError("The change couldn't be saved. Nothing was changed.", underlying: error)
        }
    }
}
