import Foundation
import CoreData
import CloudKit
import os

// MARK: - Deduplicate Lessons & Presentations

nonisolated extension DataCleanupService {

    // swiftlint:disable cyclomatic_complexity
    /// Deduplicate draft CDLessonAssignment records that refer to the same lesson and identical student set.
    /// Keeps the earliest `createdAt` as canonical, merges flags, and deletes the rest.
    static func deduplicateDraftLessonAssignments(using context: NSManagedObjectContext) {
        let draftRaw = LessonAssignmentState.draft.rawValue
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(format: "stateRaw == %@", draftRaw)
        let candidates = context.safeFetch(request)
        guard !candidates.isEmpty else { return }

        // Group by (lessonID + sorted studentIDs)
        let groups = candidates.grouped { la -> String in
            let sortedIDs = la.studentIDs.sorted()
            return la.lessonID + "|" + sortedIDs.joined(separator: ",")
        }

        var changed = false
        for (_, sequence) in groups {
            guard sequence.count > 1 else { continue }
            guard let canonical = sequence.sorted(by: { lhs, rhs in
                let lhsDate = lhs.createdAt ?? Date.distantPast
                let rhsDate = rhs.createdAt ?? Date.distantPast
                if lhsDate != rhsDate {
                    return lhsDate < rhsDate
                }
                return (lhs.id ?? UUID()).uuidString < (rhs.id ?? UUID()).uuidString
            }).first else { continue }
            let duplicates = sequence.filter { $0.id != canonical.id }

            if duplicates.contains(where: { $0.needsPractice }) {
                canonical.needsPractice = true
            }
            if duplicates.contains(where: { $0.needsAnotherPresentation }) {
                canonical.needsAnotherPresentation = true
            }
            if canonical.notes.trimmed().isEmpty {
                if let firstNote = duplicates.map({ $0.notes }).first(where: { !$0.trimmed().isEmpty }) {
                    canonical.notes = firstNote
                }
            }
            if canonical.followUpWork.trimmed().isEmpty {
                if let firstFU = duplicates.map({ $0.followUpWork }).first(where: { !$0.trimmed().isEmpty }) {
                    canonical.followUpWork = firstFU
                }
            }

            for d in duplicates {
                // Re-parent the duplicate's notes onto the survivor first —
                // unifiedNotes is a Cascade relationship, so a raw delete would
                // destroy any observation notes attached to the duplicate draft —
                // and point year-plan entries promoted into the duplicate at the
                // survivor, which holds the same children.
                PresentationRecordCleanup.prepareToMerge(d, into: canonical, in: context)
                context.delete(d)
            }
            changed = true
        }

        if changed { context.safeSave() }
    }

    @discardableResult
    static func deduplicateLessonsStrong(
        using context: NSManagedObjectContext,
        container: NSPersistentCloudKitContainer? = nil,
        scope: DeduplicationScope = .everything
    ) -> Int {
        deduplicate(CDLesson.self, using: context, container: container, scope: scope, merge: mergeLesson)
    }

    @discardableResult
    static func deduplicateLessonPresentationsStrong(
        using context: NSManagedObjectContext,
        container: NSPersistentCloudKitContainer? = nil,
        scope: DeduplicationScope = .everything
    ) -> Int {
        deduplicate(
            CDLessonPresentation.self, using: context, container: container, scope: scope,
            merge: mergeLessonPresentation
        )
    }

    static func mergeLesson(canonical: CDLesson, duplicate: CDLesson) {
        if canonical.name.isEmpty { canonical.name = duplicate.name }
        if canonical.area.isEmpty { canonical.area = duplicate.area }
        if canonical.sequence.isEmpty { canonical.sequence = duplicate.sequence }
        if canonical.section.isEmpty { canonical.section = duplicate.section }
        if canonical.writeUp.isEmpty { canonical.writeUp = duplicate.writeUp }
        if canonical.orderInSequence == 0 && duplicate.orderInSequence != 0 {
            canonical.orderInSequence = duplicate.orderInSequence
        }
        if canonical.sortIndex == 0 && duplicate.sortIndex != 0 { canonical.sortIndex = duplicate.sortIndex }
        // The old pages slot is retired (Library essentials, Step 4), but a copy's
        // slot not moved yet still names a file: carried over so the launch pass
        // (`PagesSlotMove`, after this fold) moves it, rather than lose it with the copy.
        if canonical.pagesFileBookmark == nil { canonical.pagesFileBookmark = duplicate.pagesFileBookmark }
        if canonical.pagesFileRelativePath == nil { canonical.pagesFileRelativePath = duplicate.pagesFileRelativePath }
        if canonical.personalKindRaw == nil { canonical.personalKindRaw = duplicate.personalKindRaw }
        if canonical.defaultWorkKindRaw == nil { canonical.defaultWorkKindRaw = duplicate.defaultWorkKindRaw }
        // Schema 26: its strand, and a teacher-note mark on either copy.
        if canonical.strandID == nil { canonical.strandID = duplicate.strandID }
        if duplicate.isTeacherNote { canonical.isTeacherNote = true }

        // Attachments and sample works cascade with the lesson that holds them (#12).
        for attachment in (duplicate.attachments?.allObjects as? [CDLessonAttachment]) ?? [] {
            attachment.lesson = canonical
        }
        for sampleWork in (duplicate.sampleWorks?.allObjects as? [CDSampleWork]) ?? [] {
            sampleWork.lesson = canonical
        }
        // Parsha connections only nullify, so they move rather than drift off.
        for connection in (duplicate.parshaConnections?.allObjects as? [CDParshaConnection]) ?? [] {
            connection.lesson = canonical
        }

        // Re-point duplicate lesson's notes to canonical via FK
        if let dupID = duplicate.id?.uuidString, let ctx = canonical.managedObjectContext {
            let noteReq = CDFetchRequest(CDNote.self)
            noteReq.predicate = NSPredicate(format: "lessonID == %@", dupID)
            for note in (try? ctx.fetch(noteReq)) ?? [] {
                note.lesson = canonical
            }

            // Re-point duplicate lesson's assignments to canonical via FK
            let laReq = CDFetchRequest(CDLessonAssignment.self)
            laReq.predicate = NSPredicate(format: "lessonID == %@", dupID)
            for la in (try? ctx.fetch(laReq)) ?? [] {
                la.lesson = canonical
            }
        }
    }

    static func mergeLessonPresentation(canonical: CDLessonPresentation, duplicate: CDLessonPresentation) {
        if canonical.studentID.isEmpty { canonical.studentID = duplicate.studentID }
        if canonical.lessonID.isEmpty { canonical.lessonID = duplicate.lessonID }
        if canonical.presentationID == nil { canonical.presentationID = duplicate.presentationID }
        if canonical.lastObservedAt == nil { canonical.lastObservedAt = duplicate.lastObservedAt }
        if canonical.masteredAt == nil { canonical.masteredAt = duplicate.masteredAt }
        // A mastery mark on either copy is a mastery mark on the kept one: copying
        // only the day left a row with a mastered day still reading Presented
        // (domain logic review 2026-11-20, R2).
        if SequenceStanding.isMasteryMark(duplicate), canonical.state != .proficient {
            canonical.state = .proficient
        }
        if (canonical.notes ?? "").isEmpty { canonical.notes = duplicate.notes }
        // How it went for her (schema 27): kept from whichever copy has it.
        if canonical.outcome == nil { canonical.outcome = duplicate.outcome }

        // Follow-up is one conflict-resolution bundle. Mixing an older action with
        // a newer resolution can accidentally reopen a responsibility on another
        // shared device, so copy every field from whichever bundle was updated last.
        let canonicalFollowUpDate = canonical.followUpUpdatedAt ?? .distantPast
        let duplicateFollowUpDate = duplicate.followUpUpdatedAt ?? .distantPast
        if duplicateFollowUpDate > canonicalFollowUpDate
            || (canonical.followUpActionRaw == nil && duplicate.followUpActionRaw != nil) {
            canonical.followUpActionRaw = duplicate.followUpActionRaw
            canonical.followUpReviewAt = duplicate.followUpReviewAt
            canonical.followUpResolvedAt = duplicate.followUpResolvedAt
            canonical.followUpResolutionRaw = duplicate.followUpResolutionRaw
            canonical.followUpUpdatedAt = duplicate.followUpUpdatedAt
            canonical.followUpEvidenceRaw = duplicate.followUpEvidenceRaw
            canonical.followUpNote = duplicate.followUpNote
            canonical.followUpSupportRaw = duplicate.followUpSupportRaw
        }
    }

    static func mergeLessonAssignment(canonical: CDLessonAssignment, duplicate: CDLessonAssignment) {
        var existingNoteIDs = Set((canonical.unifiedNotes as? Set<CDNote>)?.compactMap(\.id) ?? [])
        mergeNSSetRelationship(
            from: duplicate.unifiedNotes,
            addTo: canonical,
            relationshipKey: "unifiedNotes",
            existingIDs: &existingNoteIDs,
            setter: { (note: CDNote) in note.lessonAssignment = canonical }
        )
    }
}
// swiftlint:enable cyclomatic_complexity
