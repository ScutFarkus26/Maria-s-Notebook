import CoreData
import CoreGraphics
import Foundation
import Testing
@testable import CosmicDaybook

/// The weekly sweep of lesson files no record uses (plan "Lighter and
/// finished 2026-11", item 4). Each test works in a scratch iCloud container
/// (`LessonAttachmentServiceTests.Scratch`), an in-memory store and a stand-in
/// Trash; nothing touches the real container.
@Suite("Lesson files: the sweep of files no record uses")
@MainActor
struct LessonFileOrphanSweepTests {
    typealias Scratch = LessonAttachmentServiceTests.Scratch
    typealias Sweep = LessonFileOrphanSweep

    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let day: TimeInterval = 24 * 60 * 60
    /// Long enough ago to have waited out the grace.
    static let monthAgo = now.addingTimeInterval(-30 * day)

    // MARK: - Replace and remove

    @Test("Replace sends the old file to the Trash after the save, and the sweep then finds nothing left")
    func replaceTrashesTheOldFileAfterTheSave() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let service = scratch.service()
        let attachment = try service.add(
            fileAt: try scratch.write(LessonAttachmentServiceTests.pdf(), named: "circle.pdf"), to: scratch.lesson,
            title: "Area of a Circle", allowedTypes: LessonAttachmentService.pdfOrImage
        )
        let oldURL = try scratch.file(of: attachment)
        let newBytes = LessonAttachmentServiceTests.pdf(size: CGSize(width: 1224, height: 1584), shade: 0.2)
        let outcome = try await service.replace(
            attachment, withFileAt: try scratch.write(newBytes, named: "circle-v2.pdf"),
            allowedTypes: LessonAttachmentService.pdfOrImage
        )

        #expect(outcome == .replaced)
        #expect(!scratch.context.hasChanges, "the replace saved")
        #expect(scratch.trash.given.map(\.standardizedFileURL) == [oldURL.standardizedFileURL])
        #expect(!FileManager.default.fileExists(atPath: oldURL.path))
        let empty = Sweep.Ledger(storeIdentifier: "store")
        let (report, _) = try await run(scratch, ledger: empty, trash: try trash(scratch))
        #expect(report.unreferencedFiles == 0, "the new copy is the record's, and the old one is gone")
    }

    @Test("A file another record still points at survives the sweep after one record goes")
    func sharedFileSurvives() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let path = "Geometry/Circle/Shared.pdf"
        let url = try place(path, in: scratch)
        let first = try attachment(at: path, in: scratch)
        try attachment(at: path, in: scratch)
        scratch.context.delete(first)
        try scratch.context.save()
        let trash = try trash(scratch)

        let (report, next) = try await run(scratch, ledger: ledger([path]), trash: trash)

        #expect(report.unreferencedFiles == 0)
        #expect(trash.urls.isEmpty)
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(next.firstSeen.isEmpty, "a file used again is forgotten")
    }

    // MARK: - The grace

    @Test("An unreferenced file seen a week ago, old, with an import since, goes to the Trash")
    func oldUnreferencedFileGoes() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        try attachment(at: "Geometry/Circle/Kept.pdf", in: scratch)
        try place("Geometry/Circle/Kept.pdf", in: scratch)
        let bytes = Data(repeating: 7, count: 1_234)
        let stray = try place("Geometry/Circle/Stray.pdf", in: scratch, bytes: bytes)
        let trash = try trash(scratch)

        let (report, next) = try await run(scratch, ledger: ledger(["Geometry/Circle/Stray.pdf"]), trash: trash)

        #expect(trash.urls.map(\.lastPathComponent) == ["Stray.pdf"])
        #expect(!FileManager.default.fileExists(atPath: stray.path))
        #expect(report.unreferencedFiles == 1)
        #expect(report.unreferencedBytes == 1_234)
        #expect(report.trashedFiles == 1)
        #expect(report.trashedBytes == 1_234)
        #expect(next.firstSeen.isEmpty)
    }

    @Test("A first sighting only notes the file; nothing goes until a week later")
    func firstSightingWaits() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        try attachment(at: "Geometry/Circle/Kept.pdf", in: scratch)
        let stray = try place("Geometry/Circle/Stray.pdf", in: scratch)
        let trash = try trash(scratch)

        let (report, next) = try await run(scratch, ledger: Sweep.Ledger(storeIdentifier: "store"), trash: trash)

        #expect(trash.urls.isEmpty)
        #expect(FileManager.default.fileExists(atPath: stray.path))
        #expect(report.unreferencedFiles == 1)
        #expect(report.trashedFiles == 0)
        #expect(next.firstSeen == [Sweep.key("Geometry/Circle/Stray.pdf"): Self.now])
    }

    @Test("A young unreferenced file is kept, however long the ledger has known it")
    func youngFileIsKept() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        try attachment(at: "Geometry/Circle/Kept.pdf", in: scratch)
        let young = try place("Geometry/Circle/New.pdf", in: scratch, date: Self.now.addingTimeInterval(-2 * Self.day))
        let trash = try trash(scratch)

        let (report, next) = try await run(scratch, ledger: ledger(["Geometry/Circle/New.pdf"]), trash: trash)

        #expect(trash.urls.isEmpty)
        #expect(FileManager.default.fileExists(atPath: young.path))
        #expect(report.unreferencedFiles == 1)
        #expect(next.firstSeen.count == 1, "still waiting")
    }

    @Test("Without an import from iCloud since the file was first seen, it waits")
    func waitsForAnImport() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        try attachment(at: "Geometry/Circle/Kept.pdf", in: scratch)
        let stray = try place("Geometry/Circle/Stray.pdf", in: scratch)
        let trash = try trash(scratch)
        let ledger = ledger(["Geometry/Circle/Stray.pdf"])

        _ = try await run(scratch, ledger: ledger, trash: trash, lastImport: Self.now.addingTimeInterval(-9 * Self.day))
        _ = try await run(scratch, ledger: ledger, trash: trash, lastImport: nil)

        #expect(trash.urls.isEmpty)
        #expect(FileManager.default.fileExists(atPath: stray.path))
    }

    // MARK: - Not downloaded

    @Test("A file not downloaded (an iOS placeholder) is never moved, and counts by its name")
    func placeholderIsNeverTouched() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        try attachment(at: "Geometry/Circle/Kept.pdf", in: scratch)
        let placeholder = try place("Geometry/Circle/.Ghost.pdf.icloud", in: scratch)
        let trash = try trash(scratch)

        let (report, _) = try await run(scratch, ledger: ledger(["Geometry/Circle/Ghost.pdf"]), trash: trash)

        #expect(trash.urls.isEmpty)
        #expect(FileManager.default.fileExists(atPath: placeholder.path))
        #expect(report.unreferencedFiles == 1)
        #expect(report.notDownloaded == 1)
        #expect(report.trashedFiles == 0)

        try attachment(at: "Geometry/Circle/Ghost.pdf", in: scratch)
        let (named, _) = try await run(scratch, ledger: ledger([]), trash: trash)
        #expect(named.unreferencedFiles == 0, "a record naming the file counts, though only its placeholder is here")
    }

    // MARK: - What counts as a reference

    @Test("Packages, bookmark-only Pages files and kept-but-cut entities all keep their files")
    func otherReferencesKeepFiles() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        // A Pages document (a folder) on its lesson: nothing inside it is a stray.
        scratch.lesson.pagesFileRelativePath = "Geometry/Circle/Plan.pages"
        try place("Geometry/Circle/Plan.pages/Index.zip", in: scratch)
        try place("Geometry/Circle/Plan.pages/Data/image.png", in: scratch)
        // An older lesson holding only a bookmark to its Pages file.
        let older = CoreDataTestHelpers.seedLesson(in: scratch.context, name: "Circumference", area: "Geometry")
        let pages = try place("Geometry/Circumference.pdf", in: scratch)
        older.pagesFileBookmark = try scratch.storage.makeBookmark(for: pages)
        // A story (its screen was cut; the record is kept) whose bookmark points here.
        let story = NSEntityDescription.insertNewObject(forEntityName: "Story", into: scratch.context)
        let storyFile = try place("Stories/Old Story.pdf", in: scratch)
        story.setValue(try scratch.storage.makeBookmark(for: storyFile), forKey: "pdfFileBookmark")
        try scratch.context.save()
        // An unreferenced package goes as one unit.
        try place("Geometry/Circle/Old.pages/Index.zip", in: scratch, bytes: Data(repeating: 1, count: 10))
        try place("Geometry/Circle/Old.pages/Data/a.png", in: scratch, bytes: Data(repeating: 1, count: 5))
        let oldPackage = try scratch.storage.directory().appendingPathComponent("Geometry/Circle/Old.pages")
        for folder in [oldPackage, oldPackage.appendingPathComponent("Data")] {
            try FileManager.default.setAttributes(
                [.creationDate: Self.monthAgo, .modificationDate: Self.monthAgo], ofItemAtPath: folder.path
            )
        }
        let trash = try trash(scratch)

        let (report, _) = try await run(scratch, ledger: ledger(["Geometry/Circle/Old.pages"]), trash: trash)

        #expect(report.unreferencedFiles == 1)
        #expect(report.unreferencedBytes >= 15)
        #expect(trash.urls.map(\.lastPathComponent) == ["Old.pages"])
        #expect(FileManager.default.fileExists(atPath: pages.path))
        #expect(FileManager.default.fileExists(atPath: storyFile.path))
        let folder = try scratch.storage.directory()
        let inside = folder.appendingPathComponent("Geometry/Circle/Plan.pages/Index.zip")
        #expect(FileManager.default.fileExists(atPath: inside.path))
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("Geometry/Circle").path),
                "plain folders stay")
    }

    @Test("A plain folder with a dot in its name never goes with a referenced file inside it")
    func dottedFolderKeepsItsFiles() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let path = "Geometry/Level 1.5/Fractions.pdf"
        let file = try place(path, in: scratch)
        try attachment(at: path, in: scratch)
        let folder = file.deletingLastPathComponent()
        try FileManager.default.setAttributes(
            [.creationDate: Self.monthAgo, .modificationDate: Self.monthAgo], ofItemAtPath: folder.path
        )
        let trash = try trash(scratch)

        let (report, _) = try await run(scratch, ledger: ledger(["Geometry/Level 1.5"]), trash: trash)

        #expect(report.unreferencedFiles == 0)
        #expect(trash.urls.isEmpty)
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test("A file renamed in Finder is kept by the bookmark that still leads to it")
    func bookmarkFollowsARenamedFile() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let made = try place("Geometry/Circle/Plan.pdf", in: scratch)
        let record = try attachment(at: "Geometry/Circle/Plan.pdf", in: scratch)
        record.fileBookmark = try scratch.storage.makeBookmark(for: made)
        try scratch.context.save()
        let renamed = made.deletingLastPathComponent().appendingPathComponent("Plan (Danny).pdf")
        try FileManager.default.moveItem(at: made, to: renamed)
        let trash = try trash(scratch)

        let (report, _) = try await run(scratch, ledger: ledger(["Geometry/Circle/Plan (Danny).pdf"]), trash: trash)

        #expect(report.unreferencedFiles == 0, "the app opens it by its bookmark, so it's still the record's")
        #expect(trash.urls.isEmpty)
        #expect(FileManager.default.fileExists(atPath: renamed.path))
    }

    @Test("A file attached while the folder was read is not moved")
    func referencesAreReadAgainBeforeMoving() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let stray = try place("Geometry/Circle/Stray.pdf", in: scratch)
        let calls = Counter()
        let references: @Sendable () async throws -> Set<String> = {
            // The second read, right before anything moves, finds the stray attached.
            calls.next() == 1
                ? ["geometry/circle/kept.pdf"]
                : ["geometry/circle/kept.pdf", "geometry/circle/stray.pdf"]
        }
        let trash = try trash(scratch)

        let (report, _) = try await run(
            scratch, ledger: ledger(["Geometry/Circle/Stray.pdf"]), trash: trash, references: references
        )

        #expect(calls.count == 2)
        #expect(trash.urls.isEmpty)
        #expect(report.trashedFiles == 0)
        #expect(FileManager.default.fileExists(atPath: stray.path))
    }

    @Test("A notebook with no references at all, or a failed read, moves nothing")
    func emptyNotebookOrFailedReadMovesNothing() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let stray = try place("Geometry/Circle/Stray.pdf", in: scratch)
        let trash = try trash(scratch)

        let (report, _) = try await run(scratch, ledger: ledger(["Geometry/Circle/Stray.pdf"]), trash: trash)
        #expect(report.heldBack)

        await #expect(throws: ReadFailed.self) {
            _ = try await run(
                scratch, ledger: ledger(["Geometry/Circle/Stray.pdf"]), trash: trash, references: { throw ReadFailed() }
            )
        }
        #expect(trash.urls.isEmpty)
        #expect(FileManager.default.fileExists(atPath: stray.path))
    }
}
