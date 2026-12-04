//
//  LessonMergeService+Planner.swift
//  Cosmic Daybook
//
//  Where a merge finds every reference to the retired lesson, kind by kind
//  as `LibraryCensus` counts them, and what it writes in each. Reads only:
//  each change is kept as old and new value for `apply` and the undo list.
//

import CoreData
import Foundation

nonisolated extension LessonMergeService {

    struct Planner {
        let context: NSManagedObjectContext
        let retired: CDLesson
        let kept: CDLesson
        let retiredID: String
        let keptID: String
        private let retiredKey: String
        private(set) var changes: [Change] = []
        private(set) var notes: [String] = []
        private(set) var retiredStrandID = ""
        private(set) var makesRetiredStrand = false
        private var recorded: Set<String> = []

        init(context: NSManagedObjectContext, retired: CDLesson, kept: CDLesson) {
            self.context = context
            self.retired = retired
            self.kept = kept
            retiredID = retired.id?.uuidString ?? ""
            keptID = kept.id?.uuidString ?? ""
            retiredKey = LibraryCensus.normalized(retiredID)
        }

        // MARK: - Children's records

        mutating func repointChildrenRecords() {
            for type in [CDLessonPresentation.self, CDLessonAssignment.self, CDWorkModel.self, CDNote.self,
                         CDLessonRecallCheck.self, CDPlanningRecommendation.self] as [NSManagedObject.Type] {
                for record in holders(type, "lessonID") { self.record(record, "lessonID", .text(keptID)) }
            }
            for check in holders(CDLessonRecallCheck.self, "coveredByLessonID") {
                record(check, "coveredByLessonID", .text(keptID))
            }
            // A year-plan entry takes the kept lesson's place in its sequence,
            // as the launch repair would give it (`YearPlanEntryRepair`, #24).
            let groupKey = BlockingAlgorithmEngine.sequenceGroupKey(area: kept.area, sequence: kept.sequence)
            for entry in holders(CDYearPlanEntry.self, "lessonID") {
                record(entry, "lessonID", .text(keptID))
                record(entry, "sequenceGroupKey", .text(groupKey))
                record(entry, "orderInSequence", .integer(kept.orderInSequence))
            }
            repointList(CDGoingOut.self, "curriculumLinkIDs")
        }

        /// Its sample works, files and parsha ties.
        mutating func repointLessonParts() {
            for entity in ["SampleWork", "LessonAttachment", "ParshaConnection"] {
                let request = NSFetchRequest<NSManagedObject>(entityName: entity)
                request.predicate = NSPredicate(format: "lesson == %@", retired)
                for part in context.safeFetch(request) where !part.isDeleted {
                    record(part, "lesson", .lesson(keptID))
                }
            }
        }

        /// Other lessons' links to it. A link that would point the kept
        /// lesson at itself is dropped.
        mutating func repointLessonLinks() {
            repointList(CDLesson.self, "prerequisiteLessonIDs")
            repointList(CDLesson.self, "relatedLessonIDs")
            for field in ["derivedFromLessonID", "parentStoryID"] {
                for lesson in holders(CDLesson.self, field) where lesson.objectID != retired.objectID {
                    record(lesson, field, lesson.objectID == kept.objectID ? .none : .text(keptID))
                }
            }
        }

        mutating func repointOtherLinks() {
            repointList(CDResource.self, "linkedLessonIDs")
            repointList(CDStory.self, "relatedLessonIDsRaw")
            for story in candidates(CDStory.self, "relatedLessonReasonsJSON")
            where LibraryCensus.reasonKeys(story.relatedLessonReasonsJSON).contains(retiredKey) {
                record(story, "relatedLessonReasonsJSON", .text(DataCleanupService.movingReason(
                    from: retiredID, to: keptID, in: story.relatedLessonReasonsJSON
                )))
            }
            for template in holders(CDProjectAssignmentTemplate.self, "defaultLinkedLessonID") {
                record(template, "defaultLinkedLessonID", .text(keptID))
            }
            for week in candidates(CDProjectTemplateWeek.self, "linkedLessonIDsJSON")
            where LibraryCensus.jsonIDList(week.linkedLessonIDsJSON).contains(retiredKey) {
                record(week, "linkedLessonIDsJSON", .text(LessonMergeService.rewritingJSON(
                    week.linkedLessonIDsJSON, from: retiredID, to: keptID
                )))
            }
            repointTrackSteps()
        }

        private mutating func repointTrackSteps() {
            let entity = LibraryCensus.trackStepEntity
            guard context.persistentStoreCoordinator?.managedObjectModel.entitiesByName[entity] != nil,
                  let retiredUUID = retired.id, let keptUUID = kept.id else { return }
            let request = NSFetchRequest<NSManagedObject>(entityName: entity)
            request.predicate = NSPredicate(format: "lessonTemplateID == %@", retiredUUID as CVarArg)
            for step in context.safeFetch(request) where !step.isDeleted {
                record(step, "lessonTemplateID", .uuid(keptUUID))
            }
        }

        // MARK: - The retired lesson

        /// Files it under the reserved sub-area, forwards it to the kept
        /// lesson, and hands the kept lesson its album link and starred file
        /// when the kept one has none.
        mutating func retire() throws {
            if let key = retired.parshaKey?.trimmed(), !key.isEmpty,
               !DaysSinceLastLesson.isParsha(area: retired.area, sequence: retired.sequence) {
                // Its tie moves as a connection; the old key would bring the
                // connection back to it at the next strand update.
                guard hasConnection(key) else { throw MergeError.parshaTieNotMade(retired.name) }
                record(retired, "parshaKey", .none)
            }
            record(retired, "sequence", .text(LessonRetirement.strandName))
            let name = LessonRetirement.strandName
            if let strand = StrandService.Index(context: context).strand(area: retired.area, name: name),
               let id = strand.id {
                retiredStrandID = id.uuidString
            } else if let id = StrandService.stableID(area: retired.area, name: name) {
                retiredStrandID = id.uuidString
                makesRetiredStrand = true
            }
            record(retired, "strandID", retiredStrandID.isEmpty ? .none : .text(retiredStrandID))
            record(retired, "derivedFromLessonID", .text(keptID))
            handOverAlbumLink()
            handOverStarredFile()
        }

        private func hasConnection(_ key: String) -> Bool {
            let request = CDFetchRequest(CDParshaConnection.self)
            request.predicate = NSPredicate(
                format: "(lesson == %@ OR lesson == %@) AND key ==[c] %@", retired, kept, key
            )
            return context.safeFetch(request).contains { !$0.isDeleted }
        }

        private mutating func handOverAlbumLink() {
            guard (kept.albumID ?? "").trimmed().isEmpty, let album = retired.albumID,
                  !album.trimmed().isEmpty else { return }
            record(kept, "albumID", .text(album))
            record(kept, "albumPageIndex", .integer(Int64(retired.albumPageIndex)))
            record(kept, "albumLessonTitle", retired.albumLessonTitle.map(Value.text) ?? .none)
            record(kept, "albumLinkConfidence", .real(retired.albumLinkConfidence))
            notes.append("The kept lesson takes the retired lesson's album page, as it had none.")
        }

        private mutating func handOverStarredFile() {
            guard (kept.primaryAttachmentID ?? "").trimmed().isEmpty,
                  let starred = retired.primaryAttachmentID, !starred.trimmed().isEmpty,
                  changes.contains(where: { $0.entity == "LessonAttachment" && $0.recordID == starred.uppercased() })
            else { return }
            record(kept, "primaryAttachmentID", .text(starred))
            notes.append("The kept lesson's main file is the retired lesson's, as it had none.")
        }

        // MARK: - Helpers

        /// Records whose `field` names the retired lesson.
        private func holders<T: NSManagedObject>(_ type: T.Type, _ field: String) -> [T] {
            candidates(type, field).filter {
                LibraryCensus.normalized(($0.value(forKey: field) as? String) ?? "") == retiredKey
            }
        }

        /// Records whose `field` mentions the retired lesson's id anywhere.
        private func candidates<T: NSManagedObject>(_ type: T.Type, _ field: String) -> [T] {
            // The type itself, not `T`: a loop over several types passes them as NSManagedObject.
            let request = CDFetchRequest(type)
            request.predicate = NSPredicate(format: "%K CONTAINS[c] %@", field, retiredID)
            return context.safeFetch(request).filter { !$0.isDeleted }
        }

        /// A comma-separated list naming the retired lesson, naming the kept
        /// one instead (or neither, on the kept lesson itself).
        private mutating func repointList<T: NSManagedObject>(_ type: T.Type, _ field: String) {
            for holder in candidates(type, field) {
                let list = (holder.value(forKey: field) as? String) ?? ""
                guard LibraryCensus.idList(list).contains(retiredKey) else { continue }
                let onKept = holder.objectID == kept.objectID
                record(holder, field, .text(LessonMergeService.rewriting(
                    list, from: retiredID, to: keptID, dropping: onKept
                )))
            }
        }

        private mutating func record(_ object: NSManagedObject, _ field: String, _ new: Value) {
            let old = LessonMergeService.value(of: object, field)
            let id = LessonMergeService.recordID(of: object)
            let entity = object.entity.name ?? ""
            guard old != new, recorded.insert("\(entity)|\(id)|\(field)").inserted else { return }
            changes.append(Change(entity: entity, recordID: id, field: field, old: old, new: new))
        }
    }

    // MARK: - Lists

    /// `list` with `old` replaced by `new`, or left out when `dropping`;
    /// an id listed twice afterwards is listed once.
    static func rewriting(_ list: String, from old: String, to new: String, dropping: Bool) -> String {
        var seen: Set<String> = []
        var kept: [String] = []
        for piece in list.split(separator: ",") {
            let id = String(piece).trimmed()
            guard !id.isEmpty else { continue }
            let isOld = LibraryCensus.normalized(id) == LibraryCensus.normalized(old)
            if isOld, dropping { continue }
            let value = isOld ? new : id
            if seen.insert(LibraryCensus.normalized(value)).inserted { kept.append(value) }
        }
        return kept.joined(separator: ",")
    }

    /// A JSON array of ids with `old` replaced by `new`; a comma-separated
    /// list when it isn't JSON.
    static func rewritingJSON(_ json: String, from old: String, to new: String) -> String {
        guard let data = json.data(using: .utf8), let ids = try? JSONDecoder().decode([String].self, from: data) else {
            return rewriting(json, from: old, to: new, dropping: false)
        }
        let list = rewriting(ids.joined(separator: ","), from: old, to: new, dropping: false)
        let rewritten = list.split(separator: ",").map(String.init)
        guard let encoded = try? JSONEncoder().encode(rewritten), let text = String(data: encoded, encoding: .utf8)
        else { return json }
        return text
    }
}
