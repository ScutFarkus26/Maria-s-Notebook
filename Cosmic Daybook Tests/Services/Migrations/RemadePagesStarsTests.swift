import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The one-time launch pass that stars remade album pages on lessons with
/// no main file (plan "Library essentials", Step 1), on an in-memory store
/// with defaults of its own.
@Suite("Remade pages stars (launch pass)")
@MainActor
struct RemadePagesStarsTests {

    private func isolatedDefaults() throws -> (UserDefaults, String) {
        let suiteName = "RemadePagesStarsTests.\(UUID().uuidString)"
        return (try #require(UserDefaults(suiteName: suiteName)), suiteName)
    }

    private func lesson(_ name: String, in context: NSManagedObjectContext) -> CDLesson {
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: name, area: "Geometry", sequence: "Circle")
        lesson.id = UUID()
        return lesson
    }

    @discardableResult
    private func file(
        _ title: String, on lesson: CDLesson, attached: TimeInterval, scope: AttachmentScope = .lesson
    ) throws -> CDLessonAttachment {
        let context = try #require(lesson.managedObjectContext)
        let attachment = CDLessonAttachment(context: context)
        attachment.fileName = title + ".pdf"
        attachment.fileType = "pdf"
        attachment.attachedAt = Date(timeIntervalSince1970: 1_790_000_000 + attached)
        attachment.scope = scope
        attachment.lesson = lesson
        return attachment
    }

    /// The star as the store holds it, read through a context of its own.
    private func storedStar(_ lesson: CDLesson, in stack: CoreDataStack) throws -> UUID? {
        let fresh = stack.newBackgroundContext()
        let id = try #require(lesson.id)
        return fresh.performAndWait {
            let request = CDFetchRequest(CDLesson.self)
            request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
            return fresh.safeFetch(request).first?.primaryAttachmentIDUUID
        }
    }

    @Test("Stars the newest remade pages on a lesson with no star; leaves a hand-set star and other files alone")
    func starsWhatNeedsIt() throws {
        let stack = try CoreDataTestHelpers.makeInMemoryStack()
        let context = stack.viewContext
        let (defaults, suite) = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let unstarred = lesson("Area of a Circle", in: context)
        try file("Area of a Circle — remade album pages", on: unstarred, attached: 0)
        let newest = try file("Area of a Circle — Remade Album Pages", on: unstarred, attached: 100)
        try file("Teacher notes", on: unstarred, attached: 200)

        let handStarred = lesson("Circumference", in: context)
        let notes = try file("Circumference notes", on: handStarred, attached: 0)
        try file("Circumference — remade album pages", on: handStarred, attached: 100)
        handStarred.primaryAttachmentIDUUID = notes.id

        let stale = lesson("Diameter", in: context)
        let remade = try file("Diameter — remade album pages", on: stale, attached: 0)
        stale.primaryAttachmentIDUUID = UUID()

        let plain = lesson("Radius", in: context)
        try file("Radius write-up", on: plain, attached: 0)
        try context.save()

        let starred = RemadePagesStars.runIfDue(using: context, firstDownloadPending: false, defaults: defaults)

        #expect(starred == 2)
        #expect(try storedStar(unstarred, in: stack) == newest.id)
        #expect(try storedStar(handStarred, in: stack) == notes.id, "a star the guide set never moves")
        #expect(try storedStar(stale, in: stack) == remade.id, "a star on a missing file counts as none")
        #expect(try storedStar(plain, in: stack) == nil, "only remade album pages are starred")
        #expect(defaults.bool(forKey: UserDefaultsKeys.remadePagesStarsDone))
    }

    @Test("Running it again changes nothing, and once done it doesn't run until the flag is cleared")
    func idempotent() throws {
        let stack = try CoreDataTestHelpers.makeInMemoryStack()
        let context = stack.viewContext
        let (defaults, suite) = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let lesson = lesson("Area of a Circle", in: context)
        let remade = try file("Area of a Circle — remade album pages", on: lesson, attached: 0)
        try context.save()

        #expect(RemadePagesStars.runIfDue(using: context, firstDownloadPending: false, defaults: defaults) == 1)
        #expect(RemadePagesStars.runIfDue(using: context, firstDownloadPending: false, defaults: defaults) == nil)
        #expect(RemadePagesStars.run(using: context) == 0)
        #expect(!context.hasChanges)

        // A restore clears the flag; the pass looks again and finds nothing to do.
        BackupService.forgetLaunchRepairsDone(in: defaults)
        #expect(RemadePagesStars.runIfDue(using: context, firstDownloadPending: false, defaults: defaults) == 0)
        #expect(try storedStar(lesson, in: stack) == remade.id)
    }

    @Test("Waits during the first download and while something else is unsaved, leaving the flag unset")
    func waits() throws {
        let stack = try CoreDataTestHelpers.makeInMemoryStack()
        let context = stack.viewContext
        let (defaults, suite) = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let lesson = lesson("Area of a Circle", in: context)
        try file("Area of a Circle — remade album pages", on: lesson, attached: 0)
        try context.save()

        #expect(RemadePagesStars.runIfDue(using: context, firstDownloadPending: true, defaults: defaults) == nil)
        lesson.materials = "edited, not saved"
        #expect(RemadePagesStars.runIfDue(using: context, firstDownloadPending: false, defaults: defaults) == nil)
        #expect(!defaults.bool(forKey: UserDefaultsKeys.remadePagesStarsDone))
        #expect(try storedStar(lesson, in: stack) == nil)
    }

    @Test("A restore and a Re-download both clear the done flag")
    func flagCleared() throws {
        let (defaults, suite) = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(BackupService.launchRepairFlagsClearedByRestore.contains(UserDefaultsKeys.remadePagesStarsDone))

        defaults.set(true, forKey: UserDefaultsKeys.remadePagesStarsDone)
        CoreDataStack.clearLocalCacheResetFlags(in: defaults)
        #expect(!defaults.bool(forKey: UserDefaultsKeys.remadePagesStarsDone))
    }

    @Test("A sequence-wide remade file is never starred: only the lesson's own count")
    func onlyOwnFiles() throws {
        let stack = try CoreDataTestHelpers.makeInMemoryStack()
        let context = stack.viewContext
        let lesson = lesson("Area of a Circle", in: context)
        try file("Circle — remade album pages", on: lesson, attached: 0, scope: .sequence)
        try context.save()

        #expect(RemadePagesStars.run(using: context) == 0)
        #expect(lesson.primaryAttachmentID == nil)
    }
}
