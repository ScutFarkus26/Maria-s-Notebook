import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The one-time launch pass that retires a lesson's old single pages file
/// (plan "Library essentials", Step 4): the file becomes one of the lesson's
/// files through `LessonAttachmentService`, the slot is cleared in the same
/// save, and a slot whose file can't be found is left as it was. On an
/// in-memory store with a scratch Lesson Files folder and defaults of its own.
@Suite("Old pages slot move (launch pass)")
@MainActor
struct PagesSlotMoveTests {
    typealias Scratch = LessonAttachmentServiceTests.Scratch

    private static let pagesBytes = Data("Pages document stand-in".utf8)

    private func isolatedDefaults() throws -> (UserDefaults, String) {
        let suiteName = "PagesSlotMoveTests.\(UUID().uuidString)"
        return (try #require(UserDefaults(suiteName: suiteName)), suiteName)
    }

    /// Writes `bytes` at `relativePath` in the scratch Lesson Files folder.
    @discardableResult
    private func placeInLessonFiles(_ relativePath: String, in scratch: Scratch) throws -> URL {
        let url = try scratch.storage.directory().appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try Self.pagesBytes.write(to: url)
        return url
    }

    /// A file record on `lesson` with no file behind it, as the rule reads one.
    @discardableResult
    private func record(_ name: String, type: String, on lesson: CDLesson) throws -> CDLessonAttachment {
        let context = try #require(lesson.managedObjectContext)
        let attachment = CDLessonAttachment(context: context)
        attachment.fileName = name + "." + type
        attachment.fileType = type
        attachment.fileRelativePath = "Geometry/Circle/\(name).\(type)"
        attachment.attachedAt = Date(timeIntervalSince1970: 1_790_000_000)
        attachment.lesson = lesson
        return attachment
    }

    private func files(of lesson: CDLesson) -> [CDLessonAttachment] {
        ((lesson.attachments?.allObjects as? [CDLessonAttachment]) ?? []).filter { !$0.isDeleted }
    }

    /// The lesson's slot as the store holds it, read through a context of its own.
    private func storedSlot(_ lesson: CDLesson, in scratch: Scratch) throws -> (String?, Data?) {
        let fresh = scratch.stack.newBackgroundContext()
        let id = try #require(lesson.id)
        return fresh.performAndWait {
            let request = CDFetchRequest(CDLesson.self)
            request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
            let stored = fresh.safeFetch(request).first
            return (stored?.pagesFileRelativePath, stored?.pagesFileBookmark)
        }
    }

    // MARK: - Moving

    @Test("A slot's file in Lesson Files becomes the lesson's own file where it is, starred, and the slot is cleared")
    func movesAFileInLessonFiles() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let path = "Area of a Circle.pages"
        let url = try placeInLessonFiles(path, in: scratch)
        scratch.lesson.pagesFileRelativePath = path
        scratch.lesson.pagesFileBookmark = try scratch.storage.makeBookmark(for: url)
        try scratch.context.save()

        let outcome = await PagesSlotMove.run(with: scratch.service())

        #expect(outcome == PagesSlotMove.Outcome(moved: 1))
        let file = try #require(files(of: scratch.lesson).first)
        #expect(files(of: scratch.lesson).count == 1)
        #expect(file.fileRelativePath == path)
        #expect(file.fileName == "Area of a Circle.pages")
        #expect(file.fileType == "pages")
        #expect(file.scope == .lesson)
        #expect(file.fileSizeBytes == Int64(Self.pagesBytes.count))
        #expect(scratch.lesson.primaryAttachmentIDUUID == file.id)
        #expect(LessonPlanDocument.attachment(for: scratch.lesson) === file)
        #expect(!scratch.context.hasChanges)
        let (storedPath, storedBookmark) = try storedSlot(scratch.lesson, in: scratch)
        #expect(storedPath == nil)
        #expect(storedBookmark == nil)
        // Nothing on disk moved or was copied.
        #expect(try Data(contentsOf: url) == Self.pagesBytes)
        #expect(scratch.trash.given.isEmpty)
    }

    @Test("A lesson that already has pages keeps them: its old file is added, not starred")
    func keepsExistingPages() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let writeUp = try record("Write-up", type: "pdf", on: scratch.lesson)
        try placeInLessonFiles("Area of a Circle.pages", in: scratch)
        scratch.lesson.pagesFileRelativePath = "Area of a Circle.pages"
        let starredElsewhere = CoreDataTestHelpers.seedLesson(
            in: scratch.context, name: "Circumference", area: "Geometry", sequence: "Circle"
        )
        starredElsewhere.id = UUID()
        let photo = try record("Photo", type: "png", on: starredElsewhere)
        starredElsewhere.primaryAttachmentIDUUID = photo.id
        try placeInLessonFiles("Circumference.pages", in: scratch)
        starredElsewhere.pagesFileRelativePath = "Circumference.pages"
        try scratch.context.save()

        let outcome = await PagesSlotMove.run(with: scratch.service())

        #expect(outcome == PagesSlotMove.Outcome(moved: 2))
        #expect(files(of: scratch.lesson).count == 2)
        #expect(scratch.lesson.primaryAttachmentID == nil)
        #expect(LessonPlanDocument.attachment(for: scratch.lesson) === writeUp)
        #expect(starredElsewhere.primaryAttachmentIDUUID == photo.id)
        #expect(files(of: starredElsewhere).count == 2)
        #expect(scratch.lesson.pagesFileRelativePath == nil)
        #expect(starredElsewhere.pagesFileRelativePath == nil)
    }

    @Test("A bookmark-only slot outside Lesson Files is copied in under its own name; the original stays")
    func copiesAFileFromElsewhere() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let source = try scratch.write(Self.pagesBytes, named: "Golden Beads.pages")
        scratch.lesson.pagesFileBookmark = try SecurityScopedBookmark.make(for: source)
        try scratch.context.save()

        let outcome = await PagesSlotMove.run(with: scratch.service())

        #expect(outcome == PagesSlotMove.Outcome(moved: 1))
        let file = try #require(files(of: scratch.lesson).first)
        #expect(file.fileName == "Golden Beads.pages")
        #expect(file.fileRelativePath.hasPrefix("Geometry/Circle/"))
        #expect(try Data(contentsOf: scratch.file(of: file)) == Self.pagesBytes)
        #expect(FileManager.default.fileExists(atPath: source.path))
        #expect(scratch.lesson.primaryAttachmentIDUUID == file.id)
        let (storedPath, storedBookmark) = try storedSlot(scratch.lesson, in: scratch)
        #expect(storedPath == nil)
        #expect(storedBookmark == nil)
    }

    @Test("A slot whose file can't be found is left as it was and counted")
    func leavesAnUnreachableSlot() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        scratch.lesson.pagesFileRelativePath = "Gone/Area of a Circle.pages"
        try scratch.context.save()

        let outcome = await PagesSlotMove.run(with: scratch.service())

        #expect(outcome == PagesSlotMove.Outcome(leftAsTheyWere: 1))
        #expect(files(of: scratch.lesson).isEmpty)
        #expect(try storedSlot(scratch.lesson, in: scratch).0 == "Gone/Area of a Circle.pages")
    }

    @Test("Moving again, or after a restore brings the slot back, makes no second file")
    func movingAgainMakesNoSecondFile() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let (defaults, suite) = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let path = "Area of a Circle.pages"
        try placeInLessonFiles(path, in: scratch)
        scratch.lesson.pagesFileRelativePath = path
        try scratch.context.save()
        let service = { (_: NSManagedObjectContext) in scratch.service() }

        let first = await PagesSlotMove.runIfDue(
            in: scratch.context, firstDownloadPending: false, defaults: defaults, makeService: service
        )
        #expect(first == PagesSlotMove.Outcome(moved: 1))
        #expect(defaults.bool(forKey: UserDefaultsKeys.pagesSlotMoveDone))
        #expect(await PagesSlotMove.runIfDue(
            in: scratch.context, firstDownloadPending: false, defaults: defaults, makeService: service
        ) == nil)
        let moved = try #require(files(of: scratch.lesson).first)

        // A restore from before the move: the slot is back and the flag cleared.
        scratch.lesson.pagesFileRelativePath = path
        try scratch.context.save()
        BackupService.forgetLaunchRepairsDone(in: defaults)
        let again = await PagesSlotMove.runIfDue(
            in: scratch.context, firstDownloadPending: false, defaults: defaults, makeService: service
        )

        #expect(again == PagesSlotMove.Outcome(moved: 1))
        #expect(files(of: scratch.lesson).map(\.objectID) == [moved.objectID])
        #expect(scratch.lesson.primaryAttachmentIDUUID == moved.id)
        #expect(try storedSlot(scratch.lesson, in: scratch).0 == nil)
    }

    // MARK: - When it runs

    @Test("Waits during the first download and while an edit is unsaved, and never saves that edit")
    func waits() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let (defaults, suite) = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        try placeInLessonFiles("Area of a Circle.pages", in: scratch)
        scratch.lesson.pagesFileRelativePath = "Area of a Circle.pages"
        try scratch.context.save()
        let service = { (_: NSManagedObjectContext) in scratch.service() }

        #expect(await PagesSlotMove.runIfDue(
            in: scratch.context, firstDownloadPending: true, defaults: defaults, makeService: service
        ) == nil)
        scratch.lesson.materials = "edited, not saved"
        #expect(await PagesSlotMove.runIfDue(
            in: scratch.context, firstDownloadPending: false, defaults: defaults, makeService: service
        ) == nil)
        // Called straight, the move itself also leaves a context holding someone's edit.
        #expect(await PagesSlotMove.run(with: scratch.service()) == PagesSlotMove.Outcome(notYet: 1))

        #expect(!defaults.bool(forKey: UserDefaultsKeys.pagesSlotMoveDone))
        #expect(scratch.context.hasChanges)
        #expect(files(of: scratch.lesson).isEmpty)
        #expect(try storedSlot(scratch.lesson, in: scratch).0 == "Area of a Circle.pages")
    }

    @Test("A failed save takes back the move, keeps the slot and leaves the flag for the next launch")
    func failedSaveTriesAgainLater() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let (defaults, suite) = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let url = try placeInLessonFiles("Area of a Circle.pages", in: scratch)
        scratch.lesson.pagesFileRelativePath = "Area of a Circle.pages"
        try scratch.context.save()

        let outcome = await PagesSlotMove.runIfDue(
            in: scratch.context, firstDownloadPending: false, defaults: defaults,
            makeService: { _ in scratch.service(save: { _ in throw LessonAttachmentServiceTests.SaveRefused() }) }
        )

        #expect(outcome == PagesSlotMove.Outcome(notYet: 1))
        #expect(!defaults.bool(forKey: UserDefaultsKeys.pagesSlotMoveDone))
        #expect(files(of: scratch.lesson).isEmpty)
        #expect(scratch.lesson.pagesFileRelativePath == "Area of a Circle.pages")
        #expect(scratch.lesson.primaryAttachmentID == nil)
        #expect(!scratch.context.hasChanges)
        #expect(FileManager.default.fileExists(atPath: url.path))
    }

    @Test("A restore and a Re-download both clear the done flag")
    func flagCleared() throws {
        let (defaults, suite) = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(BackupService.launchRepairFlagsClearedByRestore.contains(UserDefaultsKeys.pagesSlotMoveDone))

        defaults.set(true, forKey: UserDefaultsKeys.pagesSlotMoveDone)
        CoreDataStack.clearLocalCacheResetFlags(in: defaults)
        #expect(!defaults.bool(forKey: UserDefaultsKeys.pagesSlotMoveDone))
    }
}
