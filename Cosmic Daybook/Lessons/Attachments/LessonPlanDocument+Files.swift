//
//  LessonPlanDocument+Files.swift
//  Cosmic Daybook
//
//  Where a lesson's pages are on disk, and how they open: what Open pages
//  opens and Print prints, so the two never disagree.
//

import Foundation
import OSLog
#if os(macOS)
import AppKit
#endif

extension LessonPlanDocument {
    /// The file to open for the lesson's pages: the rule's attachment
    /// (`attachment(for:)`). Nil when the lesson has none, or its file doesn't
    /// resolve. Security-scoped access isn't started here: whoever reads the
    /// file holds it.
    @MainActor
    static func fileURL(for lesson: CDLesson) -> URL? {
        attachment(for: lesson).flatMap(fileURL(of:))
    }

    /// Whether the lesson has pages to open, by the rule.
    static func hasPages(_ lesson: CDLesson) -> Bool {
        attachment(for: lesson) != nil
    }

    /// An attachment's file: its path in Lesson Files, else its bookmark.
    @MainActor
    static func fileURL(of attachment: CDLessonAttachment) -> URL? {
        if !attachment.fileRelativePath.isEmpty {
            do {
                return try LessonFileStorage.resolve(relativePath: attachment.fileRelativePath)
            } catch {
                Logger.lessons.warning("Couldn't find a lesson file by its path: \(error.localizedDescription)")
            }
        }
        return attachment.fileBookmark.flatMap(resolveBookmark)
    }

    /// Opens the lesson's pages, or says in plain words that they can't be
    /// found (Today's rows and the presentation sheet).
    @MainActor
    static func open(for lesson: CDLesson) {
        guard let url = fileURL(for: lesson) else {
            ToastService.shared.showError(
                "Couldn't open the pages. The file may have been moved or deleted. Try again in a moment."
            )
            return
        }
        open(fileAt: url)
    }

    /// Opens a lesson file once it is on this device (an iCloud file may
    /// still have to download; see `UbiquitousFile`). On iPhone and iPad,
    /// where `UIApplication.open` can't open a file, a Pages file goes to the
    /// share sheet (where Pages offers itself) and any other file to Quick
    /// Look; `DocumentPresenter` holds access until it closes (bug hunt
    /// 2026-10-17, #22; review a2 #7). The Mac opens it in its default app.
    @MainActor
    static func open(fileAt url: URL) {
        Task {
            #if os(iOS)
            let style: DocumentPresenter.Style = url.pathExtension.lowercased() == "pages" ? .share : .preview
            if let message = await DocumentPresenter.open(url, as: style).message {
                ToastService.shared.showError(message)
            }
            #elseif os(macOS)
            let needsAccess = url.startAccessingSecurityScopedResource()
            defer { if needsAccess { url.stopAccessingSecurityScopedResource() } }
            NSWorkspace.shared.open(await UbiquitousFile.localURL(for: url))
            #endif
        }
    }

    private static func resolveBookmark(_ bookmark: Data) -> URL? {
        do {
            return try SecurityScopedBookmark.resolve(bookmark).url
        } catch {
            Logger.lessons.warning("Couldn't resolve a lesson file's bookmark: \(error.localizedDescription)")
            return nil
        }
    }
}
