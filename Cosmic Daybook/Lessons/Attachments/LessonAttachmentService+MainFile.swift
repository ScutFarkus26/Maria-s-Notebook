//
//  LessonAttachmentService+MainFile.swift
//  Cosmic Daybook
//
//  Remade album pages become the lesson's main file when it has none (plan
//  "Library essentials", Step 1): the MCP attach tool and the launch pass.
//

import CoreData
import Foundation

extension LessonAttachmentService {
    /// Whether `attachment` should be starred as its lesson's main file: one
    /// of the lesson's own files, titled "… remade album pages", on a lesson
    /// whose star points at nothing it still reaches. A star the guide set by
    /// hand is never moved.
    nonisolated static func shouldStarAsPages(_ attachment: CDLessonAttachment, on lesson: CDLesson) -> Bool {
        guard !attachment.isDeleted, attachment.id != nil, attachment.scope == .lesson,
              LessonPlanDocument.isRemadePages(title: attachment.title) else { return false }
        return !LessonPlanDocument.hasValidStar(lesson)
    }

    /// Stars `attachment` as its lesson's main file when `shouldStarAsPages`
    /// says so, and saves. Returns whether it did.
    @discardableResult
    func starAsPagesIfRemade(_ attachment: CDLessonAttachment) throws -> Bool {
        guard let lesson = attachment.lesson, Self.shouldStarAsPages(attachment, on: lesson) else { return false }
        try commit { lesson.primaryAttachmentID = attachment.id?.uuidString }
        return true
    }
}
