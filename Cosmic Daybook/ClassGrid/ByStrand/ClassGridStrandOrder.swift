// ClassGridStrandOrder.swift
// An area's strands in the guide's taught order, for the Class Grid's By
// strand view and Claude's curriculum reads. Moved here from the Three Years
// view when By strand replaced it (plan "Library essentials", Step 7).

import Foundation

enum ClassGridStrandOrder {

    /// The area's sub-areas in the guide's order; `strands` are its strand places
    /// (`CurriculumMapInput.strandPlaces`), nil when it has none. The unfiled
    /// lessons' band ("Ungrouped") sits where the guide put it.
    static func orderedSequences(
        in area: String, lessons: [CurriculumLessonRef], strands: [StrandPlace]?
    ) -> [String] {
        let unique = Set(lessons.map(\.sequence).filter { !$0.isEmpty })
        let existing = Array(unique).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        return SubAreaOrder.withUngrouped(
            FilterOrderStore.loadSequenceOrder(for: area, existing: existing, strands: strands),
            hasUngrouped: lessons.contains { $0.sequence.isEmpty },
            area: area, strands: strands
        )
    }

    /// The same, with the unfiled band named "" (as the engine's columns name it).
    static func strandNames(
        in area: String, lessons: [CurriculumLessonRef], strands: [StrandPlace]?
    ) -> [String] {
        orderedSequences(in: area, lessons: lessons, strands: strands).map {
            LessonRepository.isUngroupedLabel($0) ? "" : $0
        }
    }
}
