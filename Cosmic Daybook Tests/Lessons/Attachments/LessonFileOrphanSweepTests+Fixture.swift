import CoreData
import Foundation
import Synchronization
import Testing
@testable import CosmicDaybook

/// The stand-in Trash, scratch files and runs the sweep tests share.
extension LessonFileOrphanSweepTests {
    /// A reference read that fails.
    nonisolated struct ReadFailed: Error {}

    /// Counts calls, from any thread.
    nonisolated final class Counter: Sendable {
        private let value = Mutex(0)

        var count: Int { value.withLock { $0 } }

        /// Counts one more call and returns the new count.
        func next() -> Int {
            value.withLock { count in
                count += 1
                return count
            }
        }
    }

    /// Stands in for the Trash, from any thread: moves each file into a folder
    /// of its own and remembers it.
    nonisolated final class TrashRecorder: Sendable {
        let folder: URL
        private let given = Mutex<[URL]>([])

        init(folder: URL) { self.folder = folder }

        var urls: [URL] { given.withLock { $0 } }

        func move(_ url: URL) throws {
            let count = given.withLock { list in
                list.append(url)
                return list.count
            }
            let destination = folder.appendingPathComponent("\(count)-\(url.lastPathComponent)")
            try FileManager.default.moveItem(at: url, to: destination)
        }
    }

    // MARK: - Helpers

    /// Writes `bytes` at `relativePath` in the scratch Lesson Files folder,
    /// dated `date`.
    @discardableResult
    func place(
        _ relativePath: String, in scratch: Scratch, bytes: Data = Data([1, 2, 3]),
        date: Date = LessonFileOrphanSweepTests.monthAgo
    ) throws -> URL {
        let url = try scratch.storage.directory().appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: url)
        try FileManager.default.setAttributes([.creationDate: date, .modificationDate: date], ofItemAtPath: url.path)
        return url
    }

    /// A ledger that first saw each of `paths` unreferenced eight days ago.
    func ledger(_ paths: [String]) -> Sweep.Ledger {
        let seen = Self.now.addingTimeInterval(-8 * Self.day)
        return Sweep.Ledger(
            storeIdentifier: "store",
            firstSeen: Dictionary(uniqueKeysWithValues: paths.map { (Sweep.key($0), seen) })
        )
    }

    func references(_ scratch: Scratch) -> @Sendable () async throws -> Set<String> {
        let context = scratch.context
        return { try await context.perform { try Sweep.referencedKeys(in: context, folderName: "Lesson Files") } }
    }

    func trash(_ scratch: Scratch) throws -> TrashRecorder {
        let folder = scratch.root.appendingPathComponent("SweepTrash", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return TrashRecorder(folder: folder)
    }

    func run(
        _ scratch: Scratch, ledger: Sweep.Ledger, trash: TrashRecorder,
        lastImport: Date? = LessonFileOrphanSweepTests.now.addingTimeInterval(-LessonFileOrphanSweepTests.day),
        references: (@Sendable () async throws -> Set<String>)? = nil
    ) async throws -> (report: Sweep.Report, ledger: Sweep.Ledger) {
        try await Sweep.sweep(
            storage: scratch.storage, ledger: ledger, lastImport: lastImport, now: Self.now,
            references: references ?? self.references(scratch), trash: { try trash.move($0) }
        )
    }

    /// An attachment record on the scratch lesson pointing at `relativePath`.
    @discardableResult
    func attachment(at relativePath: String, in scratch: Scratch) throws -> CDLessonAttachment {
        let record = CDLessonAttachment(context: scratch.context)
        record.fileName = (relativePath as NSString).lastPathComponent
        record.fileRelativePath = relativePath
        record.lesson = scratch.lesson
        try scratch.context.save()
        return record
    }
}
