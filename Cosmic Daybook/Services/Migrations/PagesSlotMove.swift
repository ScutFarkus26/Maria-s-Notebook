//
//  PagesSlotMove.swift
//  Cosmic Daybook
//
//  The one-time launch pass that retires a lesson's old single pages file
//  (plan "Library essentials", Step 4): each lesson still holding one in
//  `pagesFileRelativePath` / `pagesFileBookmark` gets it as one of its lesson
//  files, and the slot is cleared. Nothing in the app reads the slot after
//  this; the attributes stay in the model and the backup (CloudKit is
//  additive-only), and a restore that brings old values back runs it again.
//

import CoreData
import Foundation
import OSLog

/// Moves every lesson's old pages file into its lesson files through
/// `LessonAttachmentService.moveOldPagesFile(of:)`, one save per lesson.
///
/// The launch runs it on the Mac only, on the view context, after the
/// background launch repairs (`AppBootstrapper`). Unlike the remade pages
/// stars or the strand records, it makes a new record (and for a file outside
/// Lesson Files, a copy) each time it runs, and `LessonAttachment` has no
/// duplicate fold, so two devices running it before they synced would give a
/// lesson its file twice. The Mac is the one Claude attaches through, and an
/// older lesson's bookmark-only slot resolves only on the device that made it.
enum PagesSlotMove {
    private static let logger = Logger.migration

    /// What one run did, lesson by lesson.
    struct Outcome: Equatable {
        /// Lessons whose old pages file is now one of their files.
        var moved = 0
        /// Lessons whose old pages file couldn't be found or attached; their
        /// slot is left as it was.
        var leftAsTheyWere = 0
        /// Lessons to try again at the next launch (an iCloud file still on
        /// its way, an edit waiting to be saved, a save that failed).
        var notYet = 0
    }

    /// Moves what it can. Each lesson saves on its own.
    static func run(with service: LessonAttachmentService) async -> Outcome {
        let request = CDFetchRequest(CDLesson.self)
        request.predicate = NSPredicate(
            format: "(pagesFileRelativePath != nil AND pagesFileRelativePath != '') OR pagesFileBookmark != nil"
        )
        var outcome = Outcome()
        for lesson in service.context.safeFetch(request) where !lesson.isDeleted {
            do {
                switch try await service.moveOldPagesFile(of: lesson) {
                case .empty: break
                case .moved, .alreadyAttached: outcome.moved += 1
                case .unreachable: outcome.leftAsTheyWere += 1
                case .notYet: outcome.notYet += 1
                }
            } catch LessonAttachmentService.Problem.saveFailed {
                outcome.notYet += 1
            } catch {
                // Too large, not a file, a lesson gone: nothing a later launch changes.
                logger.warning(
                    "Couldn't move a lesson's old pages file: \(error.localizedDescription, privacy: .public)"
                )
                outcome.leftAsTheyWere += 1
            }
        }
        return outcome
    }

    /// `run` once per device outside the first download from iCloud (rows
    /// still on their way down would be missed) and while nothing else is
    /// unsaved. The done flag (`UserDefaultsKeys.pagesSlotMoveDone`) is set
    /// only when no lesson is waiting for another try; a restore and
    /// Re-download clear it, so the pass looks again. Returns what it did, or
    /// nil when it didn't run. `makeService` is the attachment service over
    /// `context`; tests pass one over a scratch folder.
    @discardableResult
    static func runIfDue(
        in context: NSManagedObjectContext,
        firstDownloadPending: Bool,
        defaults: UserDefaults = .standard,
        makeService: (NSManagedObjectContext) -> LessonAttachmentService = { LessonAttachmentService(context: $0) }
    ) async -> Outcome? {
        let flag = UserDefaultsKeys.pagesSlotMoveDone
        guard !firstDownloadPending, !defaults.bool(forKey: flag), !context.hasChanges else { return nil }
        let outcome = await run(with: makeService(context))
        if outcome.notYet == 0 { defaults.set(true, forKey: flag) }
        if outcome != Outcome() {
            logger.notice("""
                Old pages files: \(outcome.moved, privacy: .public) moved into their lessons' files, \
                \(outcome.leftAsTheyWere, privacy: .public) not found and left as they were, \
                \(outcome.notYet, privacy: .public) to try again at the next launch
                """)
        }
        return outcome
    }
}
