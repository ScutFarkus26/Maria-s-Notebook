//
//  LessonFileOrphanSweep.swift
//  Cosmic Daybook
//
//  Lesson files no record points at any more, found and sent to the Trash.
//
//  Replacing and removing a lesson's file, and deleting a lesson, already
//  send the old file to the Trash after the save that let go of it
//  (`LessonAttachmentService`, `LessonFileStorage+Removal`). That last step is
//  best-effort: it runs detached, a file it can't move (one still only in
//  iCloud on an iPad, say) is logged and left, a quit can cut it short, and a
//  merge of duplicate lessons or a Replace restore lets go of files without
//  it. This sweep picks those up (plan "Lighter and finished 2026-11", item 4).
//
//  A file in the iCloud container is shared by every device, so a file moved
//  to the Trash here leaves them all. Hence the rules:
//  - A file any record points at stays: every path and bookmark attribute of
//    every entity in the model counts (kept-but-cut features included), and
//    the Sample Class's records while it shows. A file inside a referenced
//    package or folder stays with it. A fetch that fails stops the sweep.
//  - A file not downloaded to this device (an iOS `.icloud` placeholder, a
//    dataless file on the Mac) is never touched. It is counted by its name.
//  - A file can arrive through iCloud Drive before its record arrives through
//    CloudKit, so one is only moved once it has gone unreferenced on sweeps at
//    least `grace` apart, the notebook has finished an import from iCloud
//    since it was first seen (`ImportWatermark`, as `OrphanStudentGrace`
//    waits), and neither of its dates is within `grace` of now.
//  - Files go to the Trash, never straight to deletion, and plain folders
//    (the Area and Sequence folders) are never moved.
//

import CoreData
import Foundation
import OSLog

nonisolated enum LessonFileOrphanSweep {
    static let logger = Logger.lessons

    /// How long a file must stay unreferenced (and how old its dates must be)
    /// before it goes, and how long apart the sweeps run.
    static let grace: TimeInterval = 7 * 24 * 60 * 60

    // MARK: - Results

    /// What one sweep found and did.
    nonisolated struct Report: Codable, Equatable, Sendable {
        var ranAt: Date
        /// Files on disk that no record points at.
        var unreferencedFiles = 0
        var unreferencedBytes: Int64 = 0
        /// Of those, the ones moved to the Trash this time.
        var trashedFiles = 0
        var trashedBytes: Int64 = 0
        /// Unreferenced files not downloaded to this device, left alone.
        var notDownloaded = 0
        /// True when the sweep found files but no record pointing at any
        /// file, and so moved nothing (an empty or half-loaded notebook).
        var heldBack = false
    }

    /// Files first seen unreferenced, by `LessonFileStorage.pathKey`, kept for
    /// one notebook store (`NSPersistentStore.identifier`): a store rebuilt by
    /// Reset Local Cache starts a new ledger.
    nonisolated struct Ledger: Equatable, Sendable {
        var storeIdentifier: String?
        var firstSeen: [String: Date] = [:]

        /// This ledger for `store`; empty when it was kept for another one.
        func forStore(_ store: String?) -> Ledger {
            store == storeIdentifier ? self : Ledger(storeIdentifier: store)
        }
    }

    /// A file or package in the Lesson Files folder.
    nonisolated struct Item: Sendable {
        let url: URL
        let relativePath: String
        var key: String { LessonFileOrphanSweep.key(relativePath) }
        /// A package, or a folder with an extension taken for one.
        var isFolder = false
        /// An iOS placeholder or a dataless file: its bytes aren't here.
        let notDownloaded: Bool
        let bytes: Int64
        /// The later of its creation and modification dates (a package's
        /// newest file's), nil when neither can be read.
        let lastDate: Date?
    }

    nonisolated enum Stop: Error, Equatable {
        /// iCloud isn't available, so the folder would be the local stand-in.
        case noICloud
    }

    // MARK: - The sweep

    /// One sweep of `storage`'s folder: finds the files `references` (read
    /// twice, again right before anything moves) doesn't hold, updates
    /// `ledger`, and hands the ones that waited out `grace` to `trash`.
    /// `lastImport` is when the notebook's last finished import from iCloud
    /// began. Throws, having moved nothing, when a reference read fails.
    @concurrent
    static func sweep(
        storage: ManagedPDFFileStorage,
        ledger: Ledger,
        lastImport: Date?,
        now: Date = Date(),
        grace: TimeInterval = LessonFileOrphanSweep.grace,
        references: @escaping @Sendable () async throws -> Set<String>,
        trash: @escaping @Sendable (URL) throws -> Void = { try UbiquitousFile.coordinatedTrash($0) }
    ) async throws -> (report: Report, ledger: Ledger) {
        guard storage.ubiquityContainer.url() != nil else { throw Stop.noICloud }
        let items = try scan(storage.directory())
        var report = Report(ranAt: now)
        let referenced = try await references()
        let unreferenced = items.filter { !isReferenced($0, by: referenced) }
        report.unreferencedFiles = unreferenced.count
        report.unreferencedBytes = unreferenced.reduce(0) { $0 + $1.bytes }
        report.notDownloaded = unreferenced.filter(\.notDownloaded).count
        guard !(referenced.isEmpty && !items.isEmpty) else {
            report.heldBack = true
            return (report, ledger)
        }

        var next = ledger
        let current = Set(unreferenced.map(\.key))
        next.firstSeen = ledger.firstSeen.filter { current.contains($0.key) }
        var ready: [Item] = []
        for item in unreferenced where !item.notDownloaded {
            guard let firstSeen = next.firstSeen[item.key] else {
                next.firstSeen[item.key] = now
                continue
            }
            if mayGo(item, firstSeen: firstSeen, lastImport: lastImport, now: now, grace: grace) {
                ready.append(item)
            }
        }
        guard !ready.isEmpty else { return (report, next) }

        // Anything could have been attached while the folder was read.
        let again = try await references()
        for item in ready where !isReferenced(item, by: again) {
            do {
                try trash(item.url)
                report.trashedFiles += 1
                report.trashedBytes += item.bytes
                next.firstSeen[item.key] = nil
            } catch {
                logger.warning("Couldn't move a lesson file no record uses to the Trash: \(error.localizedDescription)")
            }
        }
        return (report, next)
    }

    /// Whether an unreferenced, downloaded file may go: first seen at least
    /// `grace` ago, an import from iCloud begun since, and its own dates at
    /// least `grace` old (an unreadable date never counts as old).
    static func mayGo(_ item: Item, firstSeen: Date, lastImport: Date?, now: Date, grace: TimeInterval) -> Bool {
        guard !item.notDownloaded, now.timeIntervalSince(firstSeen) >= grace,
              let lastImport, lastImport > firstSeen,
              let lastDate = item.lastDate, now.timeIntervalSince(lastDate) >= grace else { return false }
        return true
    }

    /// Whether `item`, or a folder or package it sits in, is among
    /// `referenced`; for a folder, also whether anything inside it is (a plain
    /// folder with a dot in its name is taken for a package, and must not go
    /// with the files in it).
    static func isReferenced(_ item: Item, by referenced: Set<String>) -> Bool {
        let key = item.key
        var path = key
        while !path.isEmpty {
            if referenced.contains(path) { return true }
            guard let slash = path.lastIndex(of: "/") else { break }
            path = String(path[..<slash])
        }
        guard item.isFolder else { return false }
        let inside = key + "/"
        return referenced.contains { $0.hasPrefix(inside) }
    }

    /// A relative path as the sweep compares it: `LessonFileStorage.pathKey`
    /// (standardized, lowercased), in one Unicode form, so an accented name
    /// written two ways is still one file.
    static func key(_ relativePath: String) -> String {
        LessonFileStorage.pathKey(relativePath).precomposedStringWithCanonicalMapping
    }
}

// MARK: - Reading the folder

nonisolated extension LessonFileOrphanSweep {

    private static let placeholderSuffix = ".icloud"

    /// The files and packages under `root`, with every iOS placeholder listed
    /// under the name of the file it stands in for. Plain folders are walked,
    /// never listed; a folder with an extension (a Pages document on a device
    /// that doesn't know the type) counts as a package. Other hidden files
    /// are passed over.
    static func scan(_ root: URL) throws -> [Item] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isHiddenKey]
        let rootPath = root.resolvingSymlinksInPath().standardizedFileURL.path
        guard let walker = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: keys, options: [.skipsPackageDescendants]
        ) else { return [] }
        var items: [Item] = []
        for case let url as URL in walker {
            let name = url.lastPathComponent
            let values = try? url.resourceValues(forKeys: Set(keys))
            let isDirectory = values?.isDirectory == true
            if name.hasPrefix(".") {
                if isDirectory { walker.skipDescendants() }
                if let item = placeholderItem(url, rootPath: rootPath) { items.append(item) }
                continue
            }
            if isDirectory, values?.isPackage != true, url.pathExtension.isEmpty { continue }
            if isDirectory { walker.skipDescendants() }
            guard let relative = relativePath(of: url, under: rootPath) else { continue }
            let (bytes, lastDate) = measure(url, isDirectory: isDirectory)
            items.append(Item(
                url: url, relativePath: relative, isFolder: isDirectory,
                notDownloaded: UbiquitousFile.needsDownload(url), bytes: bytes, lastDate: lastDate
            ))
        }
        return items
    }

    /// `.<name>.icloud` as the not-downloaded item `<name>` beside it.
    private static func placeholderItem(_ url: URL, rootPath: String) -> Item? {
        let name = url.lastPathComponent
        guard name.hasSuffix(placeholderSuffix), name.count > 1 + placeholderSuffix.count else { return nil }
        let itemName = String(name.dropFirst().dropLast(placeholderSuffix.count))
        let itemURL = url.deletingLastPathComponent().appendingPathComponent(itemName)
        guard let relative = relativePath(of: itemURL, under: rootPath) else { return nil }
        return Item(url: itemURL, relativePath: relative, notDownloaded: true, bytes: 0, lastDate: nil)
    }

    private static func relativePath(of url: URL, under rootPath: String) -> String? {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        guard path.hasPrefix(rootPath + "/") else { return nil }
        return String(path.dropFirst(rootPath.count + 1))
    }

    /// Its size in bytes and its latest date; a package's, summed over and
    /// taken from everything in it.
    private static func measure(_ url: URL, isDirectory: Bool) -> (Int64, Date?) {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .creationDateKey, .contentModificationDateKey]
        var bytes: Int64 = 0
        var latest: Date?
        func add(_ file: URL) {
            guard let values = try? file.resourceValues(forKeys: keys) else { return }
            bytes += Int64(values.fileSize ?? 0)
            for date in [values.creationDate, values.contentModificationDate].compactMap({ $0 }) {
                latest = max(latest ?? date, date)
            }
        }
        add(url)
        if isDirectory, let inside = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) {
            for case let file as URL in inside { add(file) }
        }
        return (bytes, latest)
    }
}

// MARK: - What the records point at

nonisolated extension LessonFileOrphanSweep {

    /// Every place a record in `context` (saved or not) could point into the
    /// folder named `folderName`, as sweep `key`s: each String attribute whose
    /// name says it is a path, and for each bookmark attribute both the path
    /// it was made for and where it leads now (the app opens a file by its
    /// bookmark first, so a file renamed in Finder is still the record's), of
    /// every entity in the model. A relative path kept for another folder only
    /// adds a key that keeps a file, never one that loses it. Throws when a
    /// fetch fails, or when a record holds a bookmark that can't be read and
    /// no path beside it: what it points at is then unknown. Records are read
    /// as objects, not dictionaries, so a bookmark kept outside the store
    /// (external storage) comes back as its bytes. Call inside the context's
    /// `perform`.
    static func referencedKeys(in context: NSManagedObjectContext, folderName: String) throws -> Set<String> {
        guard let model = context.persistentStoreCoordinator?.managedObjectModel else { return [] }
        var keys = Set<String>()
        for entity in model.entities where !entity.isAbstract {
            guard let name = entity.name else { continue }
            let paths = entity.attributesByName.values.filter { isPathAttribute($0) }.map(\.name)
            let bookmarks = entity.attributesByName.values.filter { isBookmarkAttribute($0) }.map(\.name)
            guard !paths.isEmpty || !bookmarks.isEmpty else { continue }
            let request = NSFetchRequest<NSManagedObject>(entityName: name)
            // Only records with something in one of the fields (a note with a photo, say).
            request.predicate = NSCompoundPredicate(
                orPredicateWithSubpredicates: (paths + bookmarks).map { NSPredicate(format: "%K != nil", $0) }
            )
            request.includesSubentities = false
            request.propertiesToFetch = paths + bookmarks
            request.returnsObjectsAsFaults = false
            request.fetchBatchSize = 200
            for record in try context.fetch(request) where !record.isDeleted {
                try collect(record, paths: paths, bookmarks: bookmarks, folderName: folderName, into: &keys)
            }
        }
        keys.remove("")
        return keys
    }

    nonisolated enum UnreadableReference: Error {
        /// A bookmark with no path beside it, that couldn't be read.
        case bookmark(entity: String)
    }

    private static func collect(
        _ record: NSManagedObject, paths: [String], bookmarks: [String],
        folderName: String, into keys: inout Set<String>
    ) throws {
        var hasPath = false
        for attribute in paths {
            let raw = record.value(forKey: attribute)
            let values = (raw as? [String]) ?? [raw as? String].compactMap { $0 }
            for value in values where !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                hasPath = true
                keys.insert(key(value))
                if let tail = tail(of: value, in: folderName) { keys.insert(key(tail)) }
            }
        }
        for attribute in bookmarks {
            guard let data = record.value(forKey: attribute) as? Data, !data.isEmpty else { continue }
            if let current = resolvedPath(of: data), let tail = tail(of: current, in: folderName) {
                keys.insert(key(tail))
            }
            guard let made = URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: data)?.path else {
                if hasPath { continue }
                throw UnreadableReference.bookmark(entity: record.entity.name ?? "?")
            }
            if let tail = tail(of: made, in: folderName) { keys.insert(key(tail)) }
        }
    }

    /// Where a bookmark leads now, nil when it can't be followed here (one
    /// made on another device, a file that is gone).
    private static func resolvedPath(of bookmark: Data) -> String? {
        var stale = false
        let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI], relativeTo: nil,
                           bookmarkDataIsStale: &stale)
        return url?.resolvingSymlinksInPath().standardizedFileURL.path
    }

    /// The part of an absolute path after `/<folderName>/`, nil when it isn't in one.
    static func tail(of path: String, in folderName: String) -> String? {
        guard let range = path.range(of: "/\(folderName)/", options: .backwards) else { return nil }
        let tail = String(path[range.upperBound...])
        return tail.isEmpty ? nil : tail
    }

    private static func isPathAttribute(_ attribute: NSAttributeDescription) -> Bool {
        guard attribute.attributeType == .stringAttributeType || attribute.attributeType == .transformableAttributeType
        else { return false }
        return attribute.name.lowercased().hasSuffix("path") || attribute.name.lowercased().hasSuffix("paths")
    }

    private static func isBookmarkAttribute(_ attribute: NSAttributeDescription) -> Bool {
        attribute.attributeType == .binaryDataAttributeType && attribute.name.lowercased().contains("bookmark")
    }
}
