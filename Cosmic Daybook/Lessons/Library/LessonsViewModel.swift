// Cosmic Daybook/Lessons/Library/LessonsViewModel.swift

import Foundation
import OSLog
import CoreData

/// Provides filtering and ordering utilities for Lessons screens.
/// Methods here are pure functions and do not mutate external state.
struct LessonsViewModel {
    private static let logger = Logger.lessons
    // MARK: - Public API

    // Compute ordered unique areas using FilterOrderStore
    func areas(from lessons: [CDLesson]) -> [String] {
        let unique = Set(lessons.map { $0.area.trimmed() }.filter { !$0.isEmpty })
        let existing = Array(unique).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        return FilterOrderStore.loadAreaOrder(existing: existing)
    }

    // Compute ordered unique groups for a given area using FilterOrderStore
    func groups(for area: String, lessons: [CDLesson]) -> [String] {
        let trimmedArea = area.trimmed()
        let unique = Set(
            lessons
                // FIX: Trim lesson area before comparing to ensure "Math " matches "Math"
                .filter { $0.area.trimmed().caseInsensitiveCompare(trimmedArea) == .orderedSame }
                .map { $0.sequence.trimmed() }
                .filter { !$0.isEmpty }
        )
        let existing = Array(unique).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        // The order is the area's strands' (schema 26), read where the lessons live.
        return FilterOrderStore.loadSequenceOrder(
            for: trimmedArea, existing: existing, in: lessons.first?.managedObjectContext
        )
    }

    // MARK: - Private Helpers

    func norm(_ s: String) -> String { s.trimmed().lowercased() }

    func areaIndexMap(from lessons: [CDLesson]) -> [String: Int] {
        let list = areas(from: lessons)
        return list.enumerated().reduce(into: [:]) { $0[norm($1.element)] = $1.offset }
    }

    func sequenceIndex(for area: String, lessons: [CDLesson]) -> [String: Int] {
        let orderedSequences = groups(for: area, lessons: lessons)
        return orderedSequences.enumerated().reduce(into: [:]) { (d: inout [String: Int], p) in
            d[norm(p.element)] = p.offset
        }
    }

    // MARK: - Predicate Building
    
    func buildLessonPredicate(
        sourceFilter: LessonSource?,
        personalKindFilter: PersonalLessonKind?,
        formatFilter: LessonFormat? = nil,
        selectedArea: String?,
        selectedSequence: String?,
        searchText: String
    ) -> NSPredicate? {
        let query = searchText.trimmed()

        guard query.isEmpty else {
            return buildSourceAndKindPredicate(sourceFilter: sourceFilter, personalKindFilter: personalKindFilter)
        }

        var subpredicates: [NSPredicate] = []

        // Source filter
        if let sourceFilterRaw = sourceFilter?.rawValue {
            subpredicates.append(NSPredicate(format: "sourceRaw == %@", sourceFilterRaw))
        }

        // Personal kind filter
        let isPersonalSourceFilter = sourceFilter == .personal || sourceFilter == nil
        if let personalKindFilterRaw = personalKindFilter?.rawValue, isPersonalSourceFilter {
            subpredicates.append(NSPredicate(
                format: "sourceRaw == %@ AND (personalKindRaw == %@ OR (personalKindRaw == nil AND %@ == %@))",
                "personal", personalKindFilterRaw, personalKindFilterRaw, "personal"
            ))
        }

        // Area and sequence: a superset in SQL that `filteredLessons` narrows to the trimmed,
        // case-insensitive match. An exact `==` dropped lessons stored as "Math " or "math"
        // before that check ever saw them.
        if let trimmedArea = selectedArea?.trimmed(), !trimmedArea.isEmpty {
            subpredicates.append(NSPredicate(format: "area CONTAINS[c] %@", trimmedArea))
        }

        if let trimmedSequence = selectedSequence?.trimmed(), !trimmedSequence.isEmpty {
            subpredicates.append(NSPredicate(format: "sequence CONTAINS[c] %@", trimmedSequence))
        }

        guard !subpredicates.isEmpty else { return nil }
        return NSCompoundPredicate(andPredicateWithSubpredicates: subpredicates)
    }
    
    func buildSourceAndKindPredicate(
        sourceFilter: LessonSource?,
        personalKindFilter: PersonalLessonKind?
    ) -> NSPredicate? {
        guard let sourceFilter else {
            if let personalKindFilterRaw = personalKindFilter?.rawValue {
                return NSPredicate(
                    format: "sourceRaw == %@ AND (personalKindRaw == %@ OR (personalKindRaw == nil AND %@ == %@))",
                    "personal", personalKindFilterRaw, personalKindFilterRaw, "personal"
                )
            }
            return nil
        }

        let sourceFilterRaw = sourceFilter.rawValue

        if let personalKindFilterRaw = personalKindFilter?.rawValue, sourceFilter == .personal {
            return NSPredicate(
                format: "sourceRaw == %@ AND (personalKindRaw == %@ OR (personalKindRaw == nil AND %@ == %@))",
                "personal", personalKindFilterRaw, personalKindFilterRaw, "personal"
            )
        }

        return NSPredicate(format: "sourceRaw == %@", sourceFilterRaw as CVarArg)
    }

    struct LessonSortKey {
        let areaIdx: Int
        let groupIdx: Int
        /// Within a sub-area, the one lesson order (`LessonOrder`).
        let order: LessonOrder.Key
    }

}

// MARK: - CDLesson Status

extension LessonsViewModel {

    // MARK: - Status Counts

    /// Computes the number of students who need each lesson (have not been presented).
    /// Returns a dictionary mapping lesson UUID to student count.
    func computeLessonStatusCounts(
        for lessonIDs: [UUID],
        context: NSManagedObjectContext
    ) -> [UUID: Int] {
        guard !lessonIDs.isEmpty else { return [:] }

        var result: [UUID: Int] = [:]
        let lessonIDStrings = Set(lessonIDs.uuidStrings)

        // Fetch only un-presented CDLessonAssignment records (drafts and scheduled).
        let presentedRaw = LessonAssignmentState.presented.rawValue
        let descriptor = CDFetchRequest(CDLessonAssignment.self)
        // Scoped to the requested lessons in SQL; unsaved rows still count.
        descriptor.predicate = NSPredicate(
            format: "stateRaw != %@ AND lessonID IN %@", presentedRaw as CVarArg, Array(lessonIDStrings)
        )
        let assignments: [CDLessonAssignment]
        do {
            assignments = try context.fetch(descriptor)
        } catch {
            Self.logger.warning("Failed to fetch CDLessonAssignment: \(error)")
            return [:]
        }

        for la in assignments {
            guard lessonIDStrings.contains(la.lessonID) else { continue }
            guard let uuid = UUID(uuidString: la.lessonID) else { continue }
            result[uuid, default: 0] += 1
        }

        return result
    }
}
