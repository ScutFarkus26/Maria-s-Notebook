// LessonPagesFile.swift
// A lesson's pages, held open while Today shows them (plan "Lesson pages
// beside Today"): the side panel and the teaching view each keep one.
//
// Opening starts the file's security-scoped access (a file reached through a
// bookmark needs it) and keeps it until the pages close or switch to another
// lesson: PDFKit reads pages from the file as they scroll into view, so the
// access has to last as long as the view, not just the open. An iCloud file
// not yet on this device is downloaded first (`UbiquitousFile.ensureLocal`).

import Foundation
import OSLog
import PDFKit

@Observable
@MainActor
final class LessonPagesFile {
    enum Phase {
        /// Nothing asked for yet, or closed.
        case idle
        /// Finding the file, or waiting for it to come down from iCloud.
        case loading
        case ready(PDFDocument)
        /// The file couldn't be found or read; `message` says so plainly.
        case unavailable(message: String)
    }

    private(set) var phase: Phase = .idle
    /// The page showing, counted from 0 (the PDF view keeps it current).
    var currentPage = 0
    /// The attachment whose pages are open or opening.
    private(set) var openID: UUID?

    /// The file whose security-scoped access is held now.
    @ObservationIgnored private var accessedURL: URL?
    /// Bumped by every open and close, so an open that finishes after the
    /// pages moved on (a slow download for the lesson before) is dropped.
    @ObservationIgnored private var generation = 0

    static let notFoundMessage =
        "Couldn't open the pages. The file may have been moved or deleted. Try again in a moment."
    static let notReadyMessage =
        "Couldn't open the pages. The file may still be downloading from iCloud. Try again in a moment."

    var document: PDFDocument? {
        if case .ready(let document) = phase { return document }
        return nil
    }

    var pageCount: Int? { document?.pageCount }

    /// Opens the pages at `url` (nil: the file couldn't be found), for the
    /// attachment `id`. Asking again for the pages already open does nothing.
    func open(_ url: URL?, id: UUID) async {
        if openID == id, case .ready = phase { return }
        close()
        let mine = generation
        openID = id
        currentPage = 0
        guard let url else {
            phase = .unavailable(message: Self.notFoundMessage)
            return
        }
        phase = .loading
        if url.startAccessingSecurityScopedResource() { accessedURL = url }
        let local = await UbiquitousFile.ensureLocal(url)
        // Closed or moved to other pages while this one was coming down:
        // `close()` already gave its access back.
        guard mine == generation else { return }
        guard let local, let document = PDFDocument(url: local), document.pageCount > 0 else {
            Logger.lessons.warning("A lesson's pages couldn't be opened beside Today")
            stopAccess()
            phase = .unavailable(message: local == nil ? Self.notReadyMessage : Self.notFoundMessage)
            return
        }
        phase = .ready(document)
    }

    /// Closes the pages and gives back the file's access.
    func close() {
        generation += 1
        stopAccess()
        phase = .idle
        openID = nil
    }

    private func stopAccess() {
        accessedURL?.stopAccessingSecurityScopedResource()
        accessedURL = nil
    }

    isolated deinit {
        stopAccess()
    }
}
