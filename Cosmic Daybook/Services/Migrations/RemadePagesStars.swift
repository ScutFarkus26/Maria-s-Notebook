//
//  RemadePagesStars.swift
//  Cosmic Daybook
//
//  The one-time launch pass that stars remade album pages already attached
//  (plan "Library essentials", Step 1): before 2026-12-04 the MCP attach
//  tool never starred a file, so lessons whose remade pages came in that way
//  have no main file.
//

import CoreData
import Foundation
import OSLog

/// Stars each lesson's newest "… remade album pages" file as its main file
/// (`primaryAttachmentID`) when the lesson's star points at nothing it still
/// reaches (`LessonPlanDocument.hasValidStar`). A star the guide set is never
/// moved. Running it twice changes nothing the second time.
nonisolated enum RemadePagesStars {
    private static let logger = Logger.migration

    /// Stars what needs it. Never saves. Returns how many lessons it starred.
    @discardableResult
    static func run(using context: NSManagedObjectContext) -> Int {
        let request = CDFetchRequest(CDLessonAttachment.self)
        // A first cut by name; `isRemadePages` decides on the title.
        request.predicate = NSPredicate(
            format: "scopeRaw == %@ AND fileName CONTAINS[cd] %@",
            AttachmentScope.lesson.rawValue, LessonPlanDocument.remadePagesEnding
        )
        request.relationshipKeyPathsForPrefetching = ["lesson"]
        let remade = context.safeFetch(request).filter { attachment in
            guard !attachment.isDeleted, attachment.id != nil,
                  let lesson = attachment.lesson, !lesson.isDeleted else { return false }
            return LessonPlanDocument.isRemadePages(title: attachment.title)
        }
        let byLesson = Dictionary(grouping: remade) { $0.lesson?.objectID }
        var starred = 0
        for files in byLesson.values {
            guard let lesson = files.first?.lesson, !LessonPlanDocument.hasValidStar(lesson),
                  let newest = LessonPlanDocument.fallback(among: files), let id = newest.id else { continue }
            lesson.primaryAttachmentID = id.uuidString
            starred += 1
        }
        return starred
    }

    /// `run`, then a save, once per device outside the first download from
    /// iCloud (rows still on their way down would read as missing) and while
    /// nothing else is unsaved. The done flag
    /// (`UserDefaultsKeys.remadePagesStarsDone`) is set only after the save;
    /// a restore and Re-download clear it, so the pass looks again.
    /// Returns how many lessons it starred, or nil when it didn't run or
    /// couldn't save.
    @discardableResult
    static func runIfDue(
        using context: NSManagedObjectContext,
        firstDownloadPending: Bool,
        defaults: UserDefaults = .standard
    ) -> Int? {
        let flag = UserDefaultsKeys.remadePagesStarsDone
        guard !firstDownloadPending, !defaults.bool(forKey: flag), !context.hasChanges else { return nil }
        let starred = run(using: context)
        guard !context.hasChanges || context.safeSave() else {
            context.rollback()
            return nil
        }
        defaults.set(true, forKey: flag)
        if starred > 0 {
            logger.notice("Starred remade album pages as the main file of \(starred, privacy: .public) lesson(s)")
        }
        return starred
    }
}
