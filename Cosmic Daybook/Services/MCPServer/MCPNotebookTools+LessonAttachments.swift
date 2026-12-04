//
//  MCPNotebookTools+LessonAttachments.swift
//  Cosmic Daybook
//
//  Attaching a file on this Mac to a lesson: Claude names a remade album PDF
//  by its path, and the lesson's Files card gets a copy (plan "Lesson file
//  attachments", Decisions 6 and 7). Every change goes through
//  `LessonAttachmentService`, the Files card's own writer, including its file
//  checks; the path is checked first against the folders the guide granted
//  (`MCPAttachFolders`). Listing and removing are in +LessonAttachmentReads.
//
//  Not wrapped in `undoingOnFailure`: the service undoes exactly its own
//  change when a save fails, with a transaction of its own, and the two don't
//  nest; a replace also waits for the old file, which a scope can't span.
//

import CoreData
import Foundation

/// What the lesson-file tools reach outside the notebook: the folders a path
/// may come from, and the Lesson Files folder copies go into. Tests pass
/// scratch ones.
struct MCPLessonFiles: Sendable {
    var folders: MCPAttachFolders.Access
    var storage: ManagedPDFFileStorage
    /// Where files nothing uses any more go; nil is the Trash.
    var trash: (@Sendable ([URL]) -> Void)?

    static let live = MCPLessonFiles(folders: .live, storage: LessonFileStorage.storage, trash: nil)

    /// The Files card's writer over `context`. MCP always works on the real
    /// notebook, never the Sample Class.
    func service(for context: NSManagedObjectContext) -> LessonAttachmentService {
        LessonAttachmentService(context: context, storage: storage, trash: trash)
    }
}

extension MCPNotebookTools {

    // MARK: - Attach File to Lesson

    static func attachFileToLessonTool(
        context: @escaping MCPContextProvider, files: MCPLessonFiles
    ) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "attach_file_to_lesson",
            title: "Attach File to Lesson",
            description: "Attach a PDF or an image on this Mac to a lesson's Files card. The file is "
                + "copied into the lesson (it reaches the guide's other devices through iCloud Drive) "
                + "and the original stays where it is. The path must be inside a folder the guide "
                + "granted in Settings › Claude Desktop, or one of her album folders. A file with "
                + "the same title as one of the lesson's files replaces it (pass replace_existing: "
                + "false to refuse instead), and replace names another file to replace by its id or "
                + "title. A replaced file keeps its id, its place in the list and its main-file star; "
                + "the old copy goes to the Trash, and identical contents change nothing. A file "
                + "titled '… remade album pages' becomes the lesson's main file (its pages on "
                + "Today) when the lesson has none. The receipt cites [lessonAttachment id=<uuid>]; "
                + "list_lesson_attachments shows the files.",
            inputSchema: attachFileToLessonSchema,
            annotations: .idempotentWrite,
            handler: { arguments in
                try await attachFileToLesson(arguments: arguments, in: context(), files: files)
            }
        )
    }

    private static var attachFileToLessonSchema: JSONValue {
        [
            "type": "object",
            "properties": [
                "lesson": [
                    "type": "string",
                    "description": "Lesson id (from find_lessons) or exact name"
                ],
                "path": [
                    "type": "string",
                    "description": "The file's full path, starting with / or ~/"
                ],
                "title": [
                    "type": "string",
                    "description": .string("The name the lesson shows for the file, kept as written. "
                        + "Default: the file's name without its extension")
                ],
                "source_note": [
                    "type": "string",
                    "description": .string("Where the file came from, shown with it. On a replace, "
                        + "omit it to keep the old note; an empty string clears it")
                ],
                "replace_existing": [
                    "type": "boolean",
                    "description": .string("Whether a file with the same title replaces the lesson's "
                        + "file of that title (default true); false refuses instead")
                ],
                "replace": [
                    "type": "string",
                    "description": .string("The id (from list_lesson_attachments) or exact title of the "
                        + "lesson's file this one replaces, when the titles differ. The file keeps its id, "
                        + "place and main-file star; a title passed with it renames the file. Refused, "
                        + "with nothing changed, when the lesson has no such file")
                ]
            ],
            "required": ["lesson", "path"]
        ]
    }

    private static func attachFileToLesson(
        arguments: [String: JSONValue], in modelContext: NSManagedObjectContext, files: MCPLessonFiles
    ) async throws -> String {
        let lesson = try resolveLessonReference(try requireString(arguments, "lesson"), in: modelContext)
        let path = try requireString(arguments, "path")
        let givenTitle = nonEmpty(arguments["title"]?.stringValue)
        let title = givenTitle ?? sourceStem(of: path)
        let sourceNote = arguments["source_note"]?.stringValue
        let replaceExisting = arguments["replace_existing"]?.boolValue ?? true
        let replaceReference = nonEmpty(arguments["replace"]?.stringValue)
        let service = files.service(for: modelContext)

        return try await files.folders.withReadAccess(to: path) { file, recheck in
            do {
                // The file is checked before the title, so a refusal is about
                // the file; and checked against the folders again where it
                // really is now. The service checks once more right before it
                // copies, from the very file it copies.
                let checked = try LessonAttachmentService.validate(
                    fileAt: file, allowedTypes: LessonAttachmentService.pdfOrImage
                )
                try recheck(checked.url)
                let request = Replacement(
                    reference: replaceReference, title: title, newTitle: replaceReference == nil ? nil : givenTitle,
                    replaceExisting: replaceExisting, notes: sourceNote
                )
                if let target = try request.target(on: lesson, service: service) {
                    return try await replaceFile(target, with: file, as: request, service: service, recheck: recheck)
                }
                let attachment = try service.add(
                    fileAt: file, to: lesson, scope: .lesson, title: title, notes: sourceNote ?? "",
                    allowedTypes: LessonAttachmentService.pdfOrImage, starringRemadePages: true,
                    confirmingSource: recheck
                )
                let starred = lesson.primaryAttachmentIDUUID == attachment.id
                return "Attached \(describeFile(attachment)) to \(describeLesson(lesson)) \(cite(attachment))."
                    + (starred ? nowMainFile : "")
            } catch let problem as LessonAttachmentService.Problem {
                throw MCPToolError(problem.errorDescription ?? "Couldn't attach the file. Try again.")
            }
        }
    }

    /// Which of the lesson's files a call replaces: the one `replace` names,
    /// else the one with the same title (unless `replace_existing` is false).
    private struct Replacement {
        let reference: String?
        let title: String
        /// The title the replaced file takes; only with `replace`.
        let newTitle: String?
        let replaceExisting: Bool
        /// `source_note`: nil keeps the replaced file's note.
        let notes: String?

        /// The file to replace, nil to attach a new one; throws the refusal
        /// when `replace` names no file of the lesson, when the new title is
        /// another of its files', or when a same-title file may not be
        /// replaced. Nothing is written before any of them.
        @MainActor
        func target(on lesson: CDLesson, service: LessonAttachmentService) throws -> CDLessonAttachment? {
            if let reference {
                guard let named = MCPNotebookTools.lessonFile(reference, on: lesson, service: service) else {
                    throw MCPToolError(
                        "\(MCPNotebookTools.describeLesson(lesson)) has no file with the id or title '\(reference)'. "
                            + "Nothing was attached. list_lesson_attachments shows its files."
                    )
                }
                if let newTitle, let other = service.existingAttachment(titled: newTitle, on: lesson), other != named {
                    throw MCPToolError(
                        "\(MCPNotebookTools.describeLesson(lesson)) already has another file titled "
                            + "'\(other.title)' \(MCPNotebookTools.cite(other)). Nothing was attached."
                    )
                }
                return named
            }
            guard let existing = service.existingAttachment(titled: title, on: lesson) else { return nil }
            guard replaceExisting else {
                throw MCPToolError(MCPNotebookTools.sameTitleRefusal(existing, on: lesson))
            }
            return existing
        }
    }

    /// The lesson's own file with `reference` as its id, else as its title.
    static func lessonFile(
        _ reference: String, on lesson: CDLesson, service: LessonAttachmentService
    ) -> CDLessonAttachment? {
        if let id = UUID(uuidString: reference.trimmed()) {
            let own = (lesson.attachments?.allObjects as? [CDLessonAttachment]) ?? []
            if let match = own.first(where: { !$0.isDeleted && $0.id == id }) { return match }
        }
        return service.existingAttachment(titled: reference, on: lesson)
    }

    /// Gives `target` the new file through the Files card's own replace (the
    /// same record, so its id, place and star stay; the old copy goes to the
    /// Trash once nothing uses it), renames it when the request gives a new
    /// title, and stars it when it is remade album pages on a lesson with no
    /// main file.
    private static func replaceFile(
        _ target: CDLessonAttachment, with file: URL, as request: Replacement,
        service: LessonAttachmentService, recheck: MCPAttachFolders.Recheck
    ) async throws -> String {
        let outcome = try await service.replace(
            target, withFileAt: file, notes: request.notes, allowedTypes: LessonAttachmentService.pdfOrImage,
            confirmingSource: recheck
        )
        var renamed = false
        if let newTitle = request.newTitle, !LessonAttachmentService.sameTitle(newTitle, target.title) {
            renamed = try service.rename(target, to: newTitle)
        }
        let starred = try service.starAsPagesIfRemade(target)
        guard let lesson = target.lesson else { throw MCPToolError("Couldn't attach the file. Try again.") }
        return replaceReceipt(outcome, target, on: lesson, renamed: renamed, starred: starred)
    }

    /// The file's name without its extension: "circle-area-of-a-circle" for
    /// ".../circle-area-of-a-circle.pdf".
    static func sourceStem(of path: String) -> String {
        let name = (path.trimmed() as NSString).lastPathComponent
        let stem = (name as NSString).deletingPathExtension
        return stem.isEmpty ? name : stem
    }

    private static func sameTitleRefusal(_ existing: CDLessonAttachment, on lesson: CDLesson) -> String {
        "\(describeLesson(lesson)) already has a file titled '\(existing.title)' \(cite(existing)) "
            + "(\(existing.fileType.uppercased()), \(existing.fileSizeFormatted), added "
            + "\(dayString(existing.attachedAt))). Nothing was attached. Leave out replace_existing (or pass "
            + "true) to give that file this one's contents, or pass a different title to attach it as another file."
    }

    private static let nowMainFile = " It is now the lesson's main file, so Today's Open pages opens it."

    /// The receipt for a replace, from the record as saved. A call that
    /// changed nothing says so and is left out of the write journal.
    private static func replaceReceipt(
        _ outcome: LessonAttachmentService.ReplaceOutcome, _ attachment: CDLessonAttachment, on lesson: CDLesson,
        renamed: Bool, starred: Bool
    ) -> String {
        let file = describeFile(attachment)
        let place = "on \(describeLesson(lesson)) \(cite(attachment))"
        var receipt: String
        switch outcome {
        case .replaced:
            receipt = "Replaced \(file) \(place)."
        case .noteChanged:
            receipt = "Updated the note on \(file) \(place); its contents were already the same as that file's."
        case .unchanged:
            guard renamed || starred else {
                MCPCallOutcome.markNothingWritten()
                return "Already up to date: \(file) \(place) has the same contents as that file. Nothing changed."
            }
            receipt = "\(file) \(place) already had the same contents as that file."
        }
        if renamed { receipt += " Its title is now '\(attachment.title)'." }
        if starred {
            receipt += nowMainFile
        } else if attachment.id != nil, lesson.primaryAttachmentIDUUID == attachment.id {
            receipt += " It is still the lesson's main file."
        }
        return receipt
    }

    // MARK: - Describing a file

    /// "'Area of a Circle — remade album pages' (PDF, 606 KB)": the stored
    /// title and size, never the arguments.
    static func describeFile(_ attachment: CDLessonAttachment) -> String {
        "'\(attachment.title)' (\(attachment.fileType.uppercased()), \(attachment.fileSizeFormatted))"
    }

    static func cite(_ attachment: CDLessonAttachment) -> String {
        "[lessonAttachment id=\(attachment.id?.uuidString ?? "unknown")]"
    }
}
