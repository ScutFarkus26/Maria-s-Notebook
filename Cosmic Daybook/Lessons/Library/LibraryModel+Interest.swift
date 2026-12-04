// LibraryModel+Interest.swift
// Reads one cultural album into `StrandInterest` (plan "Library essentials",
// Step 6): its strands' lessons that can be given, in taught order, with
// their pages; who has had each (one `PresentationRecordIndex` read); and
// who asked for each (one fetch of the album's Inbox plans, the same plans
// Up next reads as "ready", `UpNextLoader.inboxPlans`). The counts are over
// the library's roster (enrolled children, test students and leavers out).

import CoreData
import Foundation

extension LibraryModel {

    /// Loads the open strands board for `area` from `lessons` (every lesson
    /// in memory).
    func loadInterest(area: String, lessons: [CDLesson], in context: NSManagedObjectContext) {
        let input = Self.interestInput(area: area, lessons: lessons, roster: roster, in: context)
        interest = StrandInterest.board(input)
    }

    static func interestInput(
        area: String, lessons: [CDLesson], roster: [String: String], in context: NSManagedObjectContext
    ) -> StrandInterest.Input {
        let live = lessons.filter { !$0.isDeleted && $0.isGivable && LessonRepository.sameFiling($0.area, area) }
        let ids = live.compactMap(\.id)
        // One fetch that brings every lesson's files along for the pages rule.
        if !ids.isEmpty {
            let request = CDFetchRequest(CDLesson.self)
            request.predicate = NSPredicate(format: "id IN %@", ids)
            request.relationshipKeyPathsForPrefetching = ["attachments"]
            _ = context.safeFetch(request)
        }

        var seen = Set<String>()
        var strands: [StrandInterest.Strand] = []
        for sequence in LessonRepository.orderedSequences(inArea: area, from: live)
        where seen.insert(sequence.normalizedForComparison()).inserted {
            let unfiled = LessonRepository.isUngroupedLabel(sequence)
            let inStrand = LessonRepository.lessonsInSequence(sequence, area: area, from: live)
            guard !inStrand.isEmpty else { continue }
            strands.append(StrandInterest.Strand(name: unfiled ? "" : sequence, lessons: inStrand.compactMap(lesson)))
        }

        let lessonIDs = Set(ids.map(\.uuidString))
        let index = PresentationRecordIndex(
            lessonIDs: lessonIDs, students: roster.isEmpty ? nil : Set(roster.keys), in: context
        )
        var input = StrandInterest.Input(area: area, strands: strands, roster: roster)
        input.had = index.givenByLesson.mapValues { Set($0.keys) }
        input.asked = asks(lessonIDs: lessonIDs, roster: Set(roster.keys), in: context)
        return input
    }

    private static func lesson(_ lesson: CDLesson) -> StrandInterest.Lesson? {
        guard let id = lesson.id?.uuidString else { return nil }
        return StrandInterest.Lesson(
            id: id, name: lesson.name, isStory: lesson.isStory,
            parentStoryID: lesson.parentStoryUUID?.uuidString,
            prerequisiteIDs: lesson.prerequisiteLessonUUIDs.map(\.uuidString),
            pages: pages(of: lesson)
        )
    }

    /// The lesson's pages by the one rule, as a file identity.
    static func pages(of lesson: CDLesson) -> StrandInterest.Pages? {
        guard let file = LessonPlanDocument.attachment(for: lesson) else { return nil }
        let id = file.id?.uuidString ?? file.objectID.uriRepresentation().absoluteString
        return StrandInterest.Pages(attachmentID: id, fileName: file.fileName.trimmed())
    }

    /// lesson id → the children an Inbox plan of it names: the asks.
    static func asks(
        lessonIDs: Set<String>, roster: Set<String>, in context: NSManagedObjectContext
    ) -> [String: Set<String>] {
        guard !lessonIDs.isEmpty else { return [:] }
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(
            format: "lessonID IN %@ AND scheduledFor == nil AND stateRaw != %@",
            Array(lessonIDs), LessonAssignmentState.presented.rawValue
        )
        var asked: [String: Set<String>] = [:]
        for plan in context.safeFetch(request) where !plan.isDeleted && !plan.isGiven {
            let children = Set(plan.studentIDs).intersection(roster)
            if !children.isEmpty { asked[plan.lessonID, default: []].formUnion(children) }
        }
        return asked
    }
}
