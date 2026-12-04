//
//  LessonPlanDocument.swift
//  Cosmic Daybook
//
//  Which of a lesson's files is its pages: the one Today's Open pages
//  button opens, Print tomorrow's pages prints, and the MCP attach tool and
//  the launch pass star (plan "Library essentials", Step 1).
//

import CoreData
import Foundation

/// The rule for a lesson's pages, in one place:
///
/// 1. The file starred as the lesson's main file (`primaryAttachmentID`),
///    when the star points at a file the lesson still reaches (its own, or a
///    sequence- or area-wide one filed with it).
/// 2. Otherwise its newest own file whose title ends "remade album pages"
///    (any case, spaces trimmed), newest by when it was attached.
/// 3. Otherwise its first own PDF, the earliest attached.
///
/// Only the lesson's own files (lesson scope) count for 2 and 3, so one
/// area-wide PDF doesn't give every lesson in the area "pages". The old
/// single pages-file slot is retired (Step 4): `PagesSlotMove` made its file
/// one of the lesson's files, starred when it was the lesson's only pages.
///
/// Nonisolated, so the launch pass can ask on a background context; call it
/// on the context's queue.
nonisolated enum LessonPlanDocument {
    /// The end of a remade album write-up's title: "Area of a Circle — remade
    /// album pages".
    static let remadePagesEnding = "remade album pages"

    /// Whether `title` ends "remade album pages", in any case, spaces trimmed.
    static func isRemadePages(title: String) -> Bool {
        title.trimmed().range(
            of: remadePagesEnding, options: [.caseInsensitive, .anchored, .backwards]
        ) != nil
    }

    /// The lesson's pages, or nil when it has none by the rule.
    static func attachment(for lesson: CDLesson) -> CDLessonAttachment? {
        if let starred = starredAttachment(of: lesson) { return starred }
        return fallback(among: ownFiles(of: lesson))
    }

    /// Whether the lesson's star points at a file it still reaches.
    static func hasValidStar(_ lesson: CDLesson) -> Bool {
        starredAttachment(of: lesson) != nil
    }

    /// The file the lesson's star points at, when the lesson still reaches
    /// it: one of its own, or a sequence- or area-wide file filed with it.
    static func starredAttachment(of lesson: CDLesson) -> CDLessonAttachment? {
        guard let starredID = lesson.primaryAttachmentIDUUID else { return nil }
        if let own = ownFiles(of: lesson, includingWide: true).first(where: { $0.id == starredID }) {
            return own
        }
        guard let context = lesson.managedObjectContext else { return nil }
        let request = CDFetchRequest(CDLessonAttachment.self)
        request.predicate = NSPredicate(format: "id == %@", starredID as CVarArg)
        request.relationshipKeyPathsForPrefetching = ["lesson"]
        return context.safeFetch(request).first { attachment in
            guard !attachment.isDeleted, let holder = attachment.lesson, !holder.isDeleted else { return false }
            switch attachment.scope {
            case .lesson: return holder.objectID == lesson.objectID
            case .sequence: return LessonFileStorage.sameSequence(holder, lesson)
            case .area: return LessonFileStorage.sameArea(holder, lesson)
            }
        }
    }

    /// Rules 2 and 3 over `files`: the newest remade album pages, else the
    /// earliest PDF. Ties (the same moment) go to the lower id, so every
    /// device picks the same file.
    static func fallback(among files: [CDLessonAttachment]) -> CDLessonAttachment? {
        let live = files.filter { !$0.isDeleted }
        let remade = live.filter { isRemadePages(title: $0.title) }
        if let newest = remade.max(by: { isEarlier($0, than: $1) }) { return newest }
        return live.filter(isPDF).min(by: { isEarlier($0, than: $1) })
    }

    /// Whether the file is a PDF, by its type.
    static func isPDF(_ attachment: CDLessonAttachment) -> Bool {
        attachment.fileType.trimmed().lowercased() == "pdf"
    }

    /// The lesson's own files: lesson scope only, unless `includingWide`.
    private static func ownFiles(of lesson: CDLesson, includingWide: Bool = false) -> [CDLessonAttachment] {
        ((lesson.attachments?.allObjects as? [CDLessonAttachment]) ?? [])
            .filter { !$0.isDeleted && (includingWide || $0.scope == .lesson) }
    }

    private static func isEarlier(_ lhs: CDLessonAttachment, than rhs: CDLessonAttachment) -> Bool {
        let left = lhs.attachedAt ?? .distantPast
        let right = rhs.attachedAt ?? .distantPast
        if left != right { return left < right }
        return (lhs.id?.uuidString ?? "") < (rhs.id?.uuidString ?? "")
    }
}
