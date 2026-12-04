import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// `attach_file_to_lesson` stars remade album pages as the lesson's main
/// file when it has none, and `replace` gives another file the new contents,
/// keeping its id and star (plan "Library essentials", Step 1). The star is
/// read back through a context of its own, never from the receipt.
extension MCPLessonAttachmentToolsTests {

    /// The lesson's main file as the store holds it.
    private func storedStar(_ fixture: LessonFileToolFixture) throws -> UUID? {
        let fresh = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        fresh.persistentStoreCoordinator = fixture.context.persistentStoreCoordinator
        let request = CDFetchRequest(CDLesson.self)
        request.predicate = NSPredicate(format: "id == %@", try #require(fixture.lesson.id) as CVarArg)
        return try fresh.fetch(request).first?.primaryAttachmentIDUUID
    }

    @Test("Remade album pages become the main file of a lesson that has none")
    func remadePagesStarred() async throws {
        let fixture = try LessonFileToolFixture()
        defer { fixture.remove() }
        let source = try fixture.write(LessonFileToolFixture.pdf(), named: "circle.pdf")

        let receipt = try await fixture.call(
            "attach_file_to_lesson", fixture.attach(source.path, title: "Area of a Circle — Remade Album Pages")
        )

        let stored = try #require(try fixture.stored().first)
        #expect(try storedStar(fixture) == stored.id)
        #expect(receipt.contains("It is now the lesson's main file"))
    }

    @Test("Another file doesn't take the star, and remade pages don't move a star the guide set")
    func starNotMoved() async throws {
        let fixture = try LessonFileToolFixture()
        defer { fixture.remove() }
        let plain = try fixture.write(LessonFileToolFixture.pdf(0.1), named: "notes.pdf")
        let remade = try fixture.write(LessonFileToolFixture.pdf(0.2), named: "circle.pdf")

        _ = try await fixture.call("attach_file_to_lesson", fixture.attach(plain.path, title: "Teacher notes"))
        #expect(try storedStar(fixture) == nil, "an ordinary file is never starred")
        let notes = try #require(try fixture.stored().first)
        fixture.lesson.primaryAttachmentIDUUID = notes.id
        try fixture.context.save()

        let receipt = try await fixture.call(
            "attach_file_to_lesson", fixture.attach(remade.path, title: "Area of a Circle — remade album pages")
        )

        #expect(try storedStar(fixture) == notes.id)
        #expect(!receipt.contains("main file"))
    }

    @Test("A star pointing at a file that's gone counts as none: the remade pages take it")
    func staleStarReplaced() async throws {
        let fixture = try LessonFileToolFixture()
        defer { fixture.remove() }
        fixture.lesson.primaryAttachmentIDUUID = UUID()
        try fixture.context.save()
        let source = try fixture.write(LessonFileToolFixture.pdf(), named: "circle.pdf")

        _ = try await fixture.call(
            "attach_file_to_lesson", fixture.attach(source.path, title: "Area of a Circle — remade album pages")
        )

        #expect(try storedStar(fixture) == fixture.stored().first?.id)
    }

    @Test("A same-title replace keeps the file's id and its main-file star, and trashes the old copy")
    func replaceKeepsStar() async throws {
        let fixture = try LessonFileToolFixture()
        defer { fixture.remove() }
        let title = "Area of a Circle — remade album pages"
        let source = try fixture.write(LessonFileToolFixture.pdf(0.1), named: "circle.pdf")
        _ = try await fixture.call("attach_file_to_lesson", fixture.attach(source.path, title: title))
        let before = try #require(try fixture.stored().first)
        #expect(try storedStar(fixture) == before.id)
        let newBytes = LessonFileToolFixture.pdf(0.8)
        try fixture.write(newBytes, named: "circle.pdf")

        let receipt = try await fixture.call("attach_file_to_lesson", fixture.attach(source.path, title: title))

        let after = try fixture.stored()
        #expect(after.map(\.id) == [before.id])
        #expect(try fixture.bytes(of: try #require(after.first)) == newBytes)
        #expect(try storedStar(fixture) == before.id)
        #expect(fixture.trash.urls.count == 1)
        #expect(receipt.contains("It is still the lesson's main file."))
    }

    @Test("replace by id gives that file the new contents and the new title, keeping its id and star")
    func replaceByID() async throws {
        let fixture = try LessonFileToolFixture()
        defer { fixture.remove() }
        let old = try fixture.write(LessonFileToolFixture.pdf(0.1), named: "old.pdf")
        let other = try fixture.write(LessonFileToolFixture.pdf(0.3), named: "other.pdf")
        _ = try await fixture.call("attach_file_to_lesson", fixture.attach(old.path, title: "Circle write-up"))
        _ = try await fixture.call("attach_file_to_lesson", fixture.attach(other.path, title: "Worksheet"))
        let first = try #require(try fixture.stored().first)
        fixture.lesson.primaryAttachmentIDUUID = first.id
        try fixture.context.save()
        let newBytes = LessonFileToolFixture.pdf(0.6)
        let new = try fixture.write(newBytes, named: "new.pdf")

        var arguments = fixture.attach(new.path, title: "Area of a Circle — remade album pages")
        arguments["replace"] = .string(try #require(first.id).uuidString)
        _ = try await fixture.call("attach_file_to_lesson", arguments)

        let after = try fixture.stored()
        #expect(after.count == 2, "still two files")
        let replaced = try #require(after.first)
        #expect(replaced.id == first.id)
        #expect(replaced.title == "Area of a Circle — remade album pages")
        #expect(try fixture.bytes(of: replaced) == newBytes)
        #expect(after.last?.title == "Worksheet")
        #expect(try storedStar(fixture) == first.id)
    }

    @Test("replace by title works when the new file's title differs")
    func replaceByTitle() async throws {
        let fixture = try LessonFileToolFixture()
        defer { fixture.remove() }
        let old = try fixture.write(LessonFileToolFixture.pdf(0.1), named: "old.pdf")
        _ = try await fixture.call("attach_file_to_lesson", fixture.attach(old.path, title: "Circle write-up"))
        let before = try #require(try fixture.stored().first)
        let new = try fixture.write(LessonFileToolFixture.pdf(0.7), named: "circle-v2.pdf")

        var arguments = fixture.attach(new.path)
        arguments["replace"] = .string("circle write-up")
        _ = try await fixture.call("attach_file_to_lesson", arguments)

        let after = try fixture.stored()
        #expect(after.map(\.id) == [before.id])
        #expect(after.first?.title == "Circle write-up", "without a title the file keeps its own")
    }

    @Test("replace naming no file of the lesson is refused, and nothing is written")
    func replaceUnknownRefused() async throws {
        let fixture = try LessonFileToolFixture()
        defer { fixture.remove() }
        let source = try fixture.write(LessonFileToolFixture.pdf(), named: "circle.pdf")

        var arguments = fixture.attach(source.path, title: "Area of a Circle — remade album pages")
        arguments["replace"] = .string("No such file")
        let message = try await fixture.refusal("attach_file_to_lesson", arguments)

        #expect(message.contains("has no file with the id or title 'No such file'"))
        try fixture.expectNothingWritten()
        #expect(try storedStar(fixture) == nil)
    }
}
