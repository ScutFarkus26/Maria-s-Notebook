//
//  MCPNotebookTools+LessonAlbumLink.swift
//  Cosmic Daybook
//
//  `update_lesson`'s album page link (`album_id` / `album_page`; plan
//  "Library essentials", Step 4): how a lesson gets linked to the album page
//  it is written up on, now that nothing in the app guesses one. Written
//  through `LessonAlbumLinks`, the lesson page's own writer. The album is
//  found before the write scope opens, since finding it can load the album
//  library.
//

import CoreData
import Foundation

extension MCPNotebookTools {
    /// What `update_lesson`'s album arguments ask for.
    enum AlbumLinkRequest: Equatable {
        case remove
        case set(AlbumLink)
    }

    /// `update_lesson`'s `album_id`.
    static let albumIDSchema: JSONValue = [
        "type": "string",
        "description": .string("Links the lesson to a page of this teaching album, the album it is written "
            + "up in: its filename, as the album=\"…\" of an [albumPage …] citation gives it (pass album_page "
            + "too). An empty string removes the lesson's album link.")
    ]

    /// `update_lesson`'s `album_page`.
    static let albumPageSchema: JSONValue = [
        "type": "integer",
        "description": "The album page to link, as a citation prints it (1-based)"
    ]

    /// The link `album_id` / `album_page` ask for, nil when neither is
    /// passed. `albums` gives the album list; it is asked only when a page is
    /// named. Refuses a half-given pair, an album this Mac doesn't have, and
    /// a page the album doesn't have.
    static func albumLinkRequest(
        _ arguments: [String: JSONValue], albums: () -> [Album]
    ) throws -> AlbumLinkRequest? {
        let page = arguments["album_page"]?.intValue
        guard let name = arguments["album_id"]?.stringValue?.trimmed() else {
            guard page == nil else {
                throw MCPToolError("album_page needs album_id, the album's filename. Nothing was changed.")
            }
            return nil
        }
        if name.isEmpty {
            guard page == nil else {
                throw MCPToolError("An empty album_id removes the album link, so leave album_page out. "
                    + "Nothing was changed.")
            }
            return .remove
        }
        guard let page else {
            throw MCPToolError("album_id needs album_page, the page to link. Nothing was changed.")
        }
        switch LessonAlbumLinks.link(toPage: page, ofAlbum: name, in: albums()) {
        case .success(let link):
            return .set(link)
        case .failure(.noAlbums):
            throw MCPToolError("No teaching albums are set up on this Mac yet, so there is no page to link. "
                + "Nothing was changed.")
        case .failure(.noSuchAlbum):
            throw MCPToolError("No album is called \"\(name)\". Use the filename from an [albumPage …] "
                + "citation (albums, view \"search\"). Nothing was changed.")
        case .failure(.noSuchPage(let pageCount)):
            throw MCPToolError("\"\(name)\" has \(pageCount) pages, so there is no page \(page). "
                + "Nothing was changed.")
        }
    }

    /// The albums on this Mac, loading the library first if nothing has yet
    /// (as the album reads do), without waiting for the search indexes.
    static func libraryAlbums() -> [Album] {
        let library = AlbumLibrary.shared
        library.bootstrapIfNeeded()
        return library.albums
    }

    /// Sets or removes the link, unsaved (the tool's one save carries it).
    /// Returns the change log's words, or nil when it changes nothing.
    static func applyAlbumLink(_ request: AlbumLinkRequest, to lesson: CDLesson) -> String? {
        switch request {
        case .remove:
            guard LessonAlbumLinks.set(nil, on: lesson) else { return nil }
            return "album page link removed"
        case .set(let link):
            guard LessonAlbumLinks.set(link, on: lesson) else { return nil }
            let page = "\(Album.title(forID: link.albumID)) p. \(link.pageIndex + 1)"
            return "album page \(page)" + (link.lessonTitle.map { " (\"\($0)\")" } ?? "")
        }
    }
}
