//
//  LessonPlanDocument+Files.swift
//  Cosmic Daybook
//
//  Where a lesson's pages are on disk: what Open pages opens and Print
//  prints, so the two never disagree.
//

import Foundation
import OSLog

extension LessonPlanDocument {
    /// The file to open for the lesson's pages: the rule's attachment
    /// (`attachment(for:)`), else the old single pages file (path, then
    /// bookmark) until a later step retires that slot. Nil when there is
    /// neither, or none resolves. Security-scoped access isn't started here:
    /// whoever reads the file holds it.
    @MainActor
    static func fileURL(for lesson: CDLesson) -> URL? {
        if let attachment = attachment(for: lesson), let url = fileURL(of: attachment) {
            return url
        }
        if let relativePath = lesson.pagesFileRelativePath, !relativePath.isEmpty {
            do {
                return try LessonFileStorage.resolve(relativePath: relativePath)
            } catch {
                Logger.lessons.warning("Couldn't find a lesson's pages file: \(error.localizedDescription)")
            }
        }
        return lesson.pagesFileBookmark.flatMap(resolveBookmark)
    }

    /// Whether the lesson has pages to open: by the rule, or the old slot.
    static func hasPages(_ lesson: CDLesson) -> Bool {
        if attachment(for: lesson) != nil { return true }
        if let relativePath = lesson.pagesFileRelativePath, !relativePath.isEmpty { return true }
        return lesson.pagesFileBookmark != nil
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

    private static func resolveBookmark(_ bookmark: Data) -> URL? {
        do {
            return try SecurityScopedBookmark.resolve(bookmark).url
        } catch {
            Logger.lessons.warning("Couldn't resolve a lesson file's bookmark: \(error.localizedDescription)")
            return nil
        }
    }
}
