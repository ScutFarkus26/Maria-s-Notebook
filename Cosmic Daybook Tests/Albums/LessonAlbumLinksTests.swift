import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// A lesson's plain album page link (plan "Library essentials", Step 4): the
/// page Claude names becomes the link, a page inside an outline entry keeps
/// its number when the library re-points links, and Remove Link clears it.
@Suite("Lesson album links")
@MainActor
struct LessonAlbumLinksTests {

    /// "Math Album.pdf", 8 pages: Introduction p. 1, Extensions p. 3 and
    /// p. 6, The Checkerboard p. 8 (one-based, as citations print them).
    private static func mathAlbum(in dir: URL) throws -> Album {
        let outline = [
            AlbumTestSupport.OutlineEntry(title: "Introduction", page: 0),
            AlbumTestSupport.OutlineEntry(title: "Extensions", page: 2),
            AlbumTestSupport.OutlineEntry(title: "Extensions", page: 5),
            AlbumTestSupport.OutlineEntry(title: "The Checkerboard", page: 7)
        ]
        let url = try AlbumTestSupport.writeAlbum(named: "Math Album.pdf", in: dir, pageCount: 8,
                                                  outline: outline)
        return try #require(Album(url: url))
    }

    // MARK: Link storage

    @Test("A lesson with no album link reads as unlinked")
    func unlinkedLessonHasNoLink() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let lesson = CDLesson(context: context)
        lesson.name = "Parts of the Flower"
        #expect(lesson.albumLink == nil)
    }

    @Test("Removing a link clears the confidence too, and saves")
    func unlinkClearsEverything() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let lesson = CDLesson(context: context)
        lesson.name = "Parts of the Flower"
        lesson.albumLink = AlbumLink(albumID: "Biology Album.pdf", pageIndex: 41,
                                     lessonTitle: "Parts of the Flower")
        lesson.albumLinkConfidence = 0.93
        context.safeSave()

        LessonAlbumLinks.unlink(lesson, in: context)

        #expect(lesson.albumLink == nil)
        #expect(lesson.albumLinkConfidence == 0)
        #expect(!context.hasChanges)
    }

    @Test("Setting a link leaves the save to the caller, and the same link again changes nothing")
    func setLeavesTheSave() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let lesson = CDLesson(context: context)
        lesson.name = "Parts of the Flower"
        context.safeSave()
        let link = AlbumLink(albumID: "Biology Album.pdf", pageIndex: 41, lessonTitle: "Parts of the Flower")

        #expect(LessonAlbumLinks.set(link, on: lesson))
        #expect(context.hasChanges)
        #expect(lesson.albumLink == link)
        context.safeSave()
        #expect(!LessonAlbumLinks.set(link, on: lesson))
        #expect(!context.hasChanges)
    }

    // MARK: Finding the page

    @Test("A page that starts an outline entry links with that entry's title")
    func pageStartingAnEntry() throws {
        let dir = try AlbumTestSupport.makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let album = try Self.mathAlbum(in: dir)

        let link = try LessonAlbumLinks.link(toPage: 6, ofAlbum: "Math Album.pdf", in: [album]).get()

        #expect(link == AlbumLink(albumID: "Math Album.pdf", pageIndex: 5, lessonTitle: "Extensions"))
    }

    @Test("A page inside an entry links with no title, and keeps its number when links are re-pointed")
    func pageInsideAnEntryStays() throws {
        let dir = try AlbumTestSupport.makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let album = try Self.mathAlbum(in: dir)
        let context = try CoreDataTestHelpers.makeContext()
        let lesson = CDLesson(context: context)
        lesson.name = "Extensions with the Checkerboard"

        let link = try LessonAlbumLinks.link(toPage: 5, ofAlbum: "Math Album.pdf", in: [album]).get()
        #expect(link == AlbumLink(albumID: "Math Album.pdf", pageIndex: 4, lessonTitle: nil))
        LessonAlbumLinks.set(link, on: lesson)
        context.safeSave()

        #expect(LessonAlbumLinks.reresolvePages(in: album, context: context) == 0)
        #expect(lesson.albumPageIndex == 4)
    }

    @Test("The album is found by its filename in any case, or by its title")
    func albumByFilenameOrTitle() throws {
        let dir = try AlbumTestSupport.makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let album = try Self.mathAlbum(in: dir)

        #expect(LessonAlbumLinks.album(named: "math album.PDF", in: [album]) === album)
        #expect(LessonAlbumLinks.album(named: " Math ", in: [album]) === album)
        #expect(LessonAlbumLinks.album(named: "Geometry Album.pdf", in: [album]) == nil)
    }

    @Test("No albums, an album this Mac doesn't have, and a page past the end are refused")
    func refusals() throws {
        let dir = try AlbumTestSupport.makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let album = try Self.mathAlbum(in: dir)

        #expect(LessonAlbumLinks.link(toPage: 1, ofAlbum: "Math Album.pdf", in: []) == .failure(.noAlbums))
        #expect(LessonAlbumLinks.link(toPage: 1, ofAlbum: "Geometry Album.pdf", in: [album])
            == .failure(.noSuchAlbum))
        #expect(LessonAlbumLinks.link(toPage: 0, ofAlbum: "Math Album.pdf", in: [album])
            == .failure(.noSuchPage(pageCount: 8)))
        #expect(LessonAlbumLinks.link(toPage: 9, ofAlbum: "Math Album.pdf", in: [album])
            == .failure(.noSuchPage(pageCount: 8)))
        #expect((try? LessonAlbumLinks.link(toPage: 8, ofAlbum: "Math Album.pdf", in: [album]).get())?.lessonTitle
            == "The Checkerboard")
    }
}
