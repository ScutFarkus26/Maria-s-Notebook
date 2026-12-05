//
//  LessonAttachmentService+PagesSlot.swift
//  Cosmic Daybook
//
//  A lesson's old single pages file (`pagesFileRelativePath` /
//  `pagesFileBookmark`) becomes one of its lesson files (plan "Library
//  essentials", Step 4). The launch pass `PagesSlotMove` asks for each lesson
//  still holding one; nothing else reads the slot now.
//

import CoreData
import Foundation

extension LessonAttachmentService {
    /// What `moveOldPagesFile(of:)` did with one lesson's slot.
    enum PagesSlotMoveResult: Equatable {
        /// The slot was empty.
        case empty
        /// The file is one of the lesson's files now, and the slot is clear.
        case moved
        /// The lesson already had a file record for that file; only the slot
        /// was cleared.
        case alreadyAttached
        /// Nothing at the slot's path or bookmark: the slot is left as it is,
        /// so the reference is never lost.
        case unreachable
        /// Not this time: unsaved edits are waiting in the context, an iCloud
        /// file elsewhere didn't come down in time, or the lesson changed while
        /// it was coming down. The slot is left; the next launch tries again.
        case notYet
    }

    /// Where the slot's file is.
    private enum SlotFile {
        /// In Lesson Files, at this relative path: it stays where it is.
        case managed(URL, relativePath: String)
        /// Elsewhere, reached through the bookmark: it is copied in.
        case elsewhere(URL)
    }

    /// Moves the lesson's old pages file into its lesson files, in one save
    /// with clearing the slot:
    /// - A file already in Lesson Files (the slot's path, or a bookmark that
    ///   leads there) keeps its place and its name; a lesson-scope record is
    ///   made for it, or the lesson's record for that same file is used (a
    ///   restore can bring the slot back after an earlier move).
    /// - A file elsewhere (an older lesson's bookmark) is copied in as `add`
    ///   copies any file, keeping its name, once it is on this device.
    /// - The file becomes the lesson's main file only when the lesson had no
    ///   pages by the rule (`LessonPlanDocument.attachment(for:)`), which is
    ///   when the slot was what Open pages opened; so what opens doesn't change.
    /// - A slot whose file can't be found is left untouched (`unreachable`).
    ///
    /// Never runs over someone else's unsaved edit: with changes waiting in
    /// the context it returns `notYet` (each save is the whole context's).
    func moveOldPagesFile(of lesson: CDLesson) async throws -> PagesSlotMoveResult {
        guard !isSampleClassroom else { throw Problem.sampleClass }
        guard !lesson.isDeleted, lesson.managedObjectContext != nil else { throw Problem.noLesson }
        let path = lesson.pagesFileRelativePath
        let bookmark = lesson.pagesFileBookmark
        guard !(path?.trimmed().isEmpty ?? true) || bookmark != nil else { return .empty }
        guard !context.hasChanges else { return .notYet }
        switch locate(path: path, bookmark: bookmark) {
        case nil:
            return .unreachable
        case .managed(let url, let relativePath):
            return try adoptOldPagesFile(at: url, relativePath: relativePath, on: lesson)
        case .elsewhere(let url):
            return try await copyInOldPagesFile(from: url, to: lesson, path: path, bookmark: bookmark)
        }
    }

    /// Clears the old pages slot, writing only what isn't clear yet.
    nonisolated static func clearPagesSlot(of lesson: CDLesson) {
        if lesson.pagesFileRelativePath != nil { lesson.pagesFileRelativePath = nil }
        if lesson.pagesFileBookmark != nil { lesson.pagesFileBookmark = nil }
    }

    // MARK: - Finding the file

    /// The slot's file: its path in Lesson Files when something is there (a
    /// file on this device or an iCloud item still to come down), else where
    /// its bookmark leads. Nil when neither leads anywhere.
    private func locate(path: String?, bookmark: Data?) -> SlotFile? {
        if let path = path?.trimmed(), !path.isEmpty,
           let url = try? storage.resolve(relativePath: path), UbiquitousFile.isAvailable(url) {
            return .managed(url, relativePath: path)
        }
        guard let bookmark,
              let url = try? SecurityScopedBookmark.resolve(bookmark, options: [.withoutUI]).url else { return nil }
        if storage.isManagedURL(url) {
            guard UbiquitousFile.isAvailable(url),
                  let relativePath = try? storage.relativePath(forManagedURL: url) else { return nil }
            return .managed(url, relativePath: relativePath)
        }
        return .elsewhere(url)
    }

    // MARK: - Moving it

    /// A record for a file already in Lesson Files, or the lesson's own record
    /// for it, then the star (when the lesson had no pages) and the cleared
    /// slot, in one save. Nothing on disk changes.
    private func adoptOldPagesFile(
        at url: URL, relativePath: String, on lesson: CDLesson
    ) throws -> PagesSlotMoveResult {
        let key = LessonFileStorage.pathKey(relativePath)
        let existing = ((lesson.attachments?.allObjects as? [CDLessonAttachment]) ?? [])
            .first { !$0.isDeleted && LessonFileStorage.pathKey($0.fileRelativePath) == key }
        let starIt = LessonPlanDocument.attachment(for: lesson) == nil
        let bookmark = existing == nil ? try? storage.makeBookmark(for: url) : nil
        try commit {
            let attachment = existing ?? CDLessonAttachment(context: context)
            if existing == nil {
                attachment.id = Self.pagesSlotAttachmentID(for: lesson)
                attachment.fileName = url.lastPathComponent
                attachment.fileBookmark = bookmark
                attachment.fileRelativePath = relativePath
                attachment.fileType = url.pathExtension.lowercased()
                attachment.fileSizeBytes = Self.sizeOnDisk(url)
                attachment.scope = .lesson
                attachment.lesson = lesson
            }
            if starIt, let id = attachment.id { lesson.primaryAttachmentID = id.uuidString }
            Self.clearPagesSlot(of: lesson)
        }
        return existing == nil ? .moved : .alreadyAttached
    }

    /// Copies a file from outside Lesson Files in as one of the lesson's files
    /// (`add`, any kind of file), once it is on this device, with the star and
    /// the cleared slot in the same save. Holds the bookmark's access while it
    /// reads.
    private func copyInOldPagesFile(
        from url: URL, to lesson: CDLesson, path: String?, bookmark: Data?
    ) async throws -> PagesSlotMoveResult {
        let needsAccess = url.startAccessingSecurityScopedResource()
        defer { if needsAccess { url.stopAccessingSecurityScopedResource() } }
        guard UbiquitousFile.isAvailable(url) else { return .unreachable }
        guard let local = await UbiquitousFile.ensureLocal(url) else { return .notYet }
        // The wait for iCloud let anything happen: to the lesson, its slot, or
        // the context.
        guard !lesson.isDeleted, lesson.managedObjectContext != nil,
              lesson.pagesFileRelativePath == path, lesson.pagesFileBookmark == bookmark,
              !context.hasChanges else { return .notYet }
        let starIt = LessonPlanDocument.attachment(for: lesson) == nil
        try add(fileAt: local, to: lesson, allowedTypes: Self.anyFile, alongside: { attachment in
            attachment.id = Self.pagesSlotAttachmentID(for: lesson)
            if starIt, let id = attachment.id { lesson.primaryAttachmentID = id.uuidString }
            Self.clearPagesSlot(of: lesson)
        })
        return .moved
    }

    /// The id a lesson's moved pages file takes, the same on every device, so
    /// two Macs that each move the slot before they sync make one record
    /// between them (the id fold keeps one: `deduplicateAllModels`).
    nonisolated static func pagesSlotAttachmentID(for lesson: CDLesson) -> UUID {
        guard let lessonID = lesson.id else { return UUID() }
        return UUID(stableFrom: "pagesSlot|\(lessonID.uuidString)")
    }

    /// The file's size, or a package's whole size; 0 when it can't be read
    /// (an iCloud item not on this device yet says so when it comes down).
    private nonisolated static func sizeOnDisk(_ url: URL) -> Int64 {
        guard let values = try? url.resourceValues(forKeys: [.isPackageKey, .fileSizeKey]) else { return 0 }
        return values.isPackage == true ? packageSize(url) : Int64(values.fileSize ?? 0)
    }
}
