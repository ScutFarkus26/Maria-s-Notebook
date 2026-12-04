import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

// Plan "Library essentials", Step 4: with the album matcher retired,
// update_lesson's album_id / album_page are how a lesson gets linked to the
// album page it is written up on. The page is found in an album list the
// test hands in, so the shared album library is never loaded or changed.

@Suite("MCP update_lesson album page link")
@MainActor
struct MCPCurriculumToolsAlbumLinkTests {
    private func makeTools() throws -> (tools: [MCPToolDefinition], context: NSManagedObjectContext) {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        return (MCPNotebookTools.makeTools(context: { context }), context)
    }

    private func call(
        _ arguments: [String: JSONValue], in tools: [MCPToolDefinition]
    ) async throws -> String {
        let tool = try #require(tools.first { $0.name == "update_lesson" })
        return try await tool.handler(arguments)
    }

    /// The refusal's message, or a marker that the call didn't refuse.
    private func refusal(_ arguments: [String: JSONValue], in tools: [MCPToolDefinition]) async -> String {
        do {
            _ = try await call(arguments, in: tools)
            return "no refusal"
        } catch let error as MCPToolError {
            return error.message
        } catch {
            return "unexpected: \(error)"
        }
    }

    /// "Math Album.pdf", 8 pages, "Extensions" starting on page 3.
    private static func mathAlbum(in dir: URL) throws -> Album {
        let outline = [
            AlbumTestSupport.OutlineEntry(title: "Introduction", page: 0),
            AlbumTestSupport.OutlineEntry(title: "Extensions", page: 2)
        ]
        let url = try AlbumTestSupport.writeAlbum(named: "Math Album.pdf", in: dir, pageCount: 8,
                                                  outline: outline)
        return try #require(Album(url: url))
    }

    @Test("An empty album_id removes the lesson's album link in the tool's one save")
    func emptyAlbumIDRemovesTheLink() async throws {
        let (tools, context) = try makeTools()
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Checkerboard")
        lesson.albumLink = AlbumLink(albumID: "Math Album.pdf", pageIndex: 2, lessonTitle: "Extensions")
        #expect(CoreDataTestHelpers.save(context))
        let id = try #require(lesson.id?.uuidString)

        let output = try await call(["lesson": .string(id), "album_id": .string("")], in: tools)

        #expect(output.contains("album page link removed"))
        #expect(lesson.albumLink == nil)
        #expect(!context.hasChanges)
    }

    @Test("Half an album link is refused before anything changes")
    func halfALinkIsRefused() async throws {
        let (tools, context) = try makeTools()
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Checkerboard")
        #expect(CoreDataTestHelpers.save(context))
        let id = try #require(lesson.id?.uuidString)

        let noAlbum = await refusal(
            ["lesson": .string(id), "name": .string("Renamed"), "album_page": .int(3)], in: tools
        )
        let noPage = await refusal(["lesson": .string(id), "album_id": .string("Math Album.pdf")], in: tools)
        let removeWithPage = await refusal(
            ["lesson": .string(id), "album_id": .string(""), "album_page": .int(3)], in: tools
        )

        #expect(noAlbum.hasPrefix("album_page needs album_id"))
        #expect(noPage.hasPrefix("album_id needs album_page"))
        #expect(removeWithPage.hasPrefix("An empty album_id removes the album link"))
        #expect(lesson.name == "Checkerboard")
        #expect(lesson.albumLink == nil)
        #expect(!context.hasChanges)
    }

    @Test("album_id and album_page name the page, and the change log says which")
    func namedPageBecomesTheLink() throws {
        let dir = try AlbumTestSupport.makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let album = try Self.mathAlbum(in: dir)
        let context = try CoreDataTestHelpers.makeContext()
        let lesson = CDLesson(context: context)
        lesson.name = "Checkerboard"

        let request = try MCPNotebookTools.albumLinkRequest(
            ["album_id": .string("Math Album.pdf"), "album_page": .int(3)], albums: { [album] }
        )
        let link = AlbumLink(albumID: "Math Album.pdf", pageIndex: 2, lessonTitle: "Extensions")
        #expect(request == .set(link))

        let change = MCPNotebookTools.applyAlbumLink(try #require(request), to: lesson)
        #expect(change == "album page Math p. 3 (\"Extensions\")")
        #expect(lesson.albumLink == link)
        #expect(MCPNotebookTools.applyAlbumLink(.set(link), to: lesson) == nil)
    }

    @Test("An album this Mac doesn't have, or a page past its end, is refused in plain words")
    func unknownAlbumOrPageIsRefused() throws {
        let dir = try AlbumTestSupport.makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let album = try Self.mathAlbum(in: dir)

        func message(_ arguments: [String: JSONValue], albums: [Album]) -> String {
            do {
                _ = try MCPNotebookTools.albumLinkRequest(arguments, albums: { albums })
                return "no refusal"
            } catch let error as MCPToolError {
                return error.message
            } catch {
                return "unexpected: \(error)"
            }
        }

        #expect(message(["album_id": .string("Geometry Album.pdf"), "album_page": .int(1)], albums: [album])
            .hasPrefix("No album is called \"Geometry Album.pdf\""))
        #expect(message(["album_id": .string("Math Album.pdf"), "album_page": .int(9)], albums: [album])
            == "\"Math Album.pdf\" has 8 pages, so there is no page 9. Nothing was changed.")
        #expect(message(["album_id": .string("Math Album.pdf"), "album_page": .int(1)], albums: [])
            .hasPrefix("No teaching albums are set up on this Mac yet"))
        #expect(try MCPNotebookTools.albumLinkRequest([:], albums: { [album] }) == nil)
    }
}
