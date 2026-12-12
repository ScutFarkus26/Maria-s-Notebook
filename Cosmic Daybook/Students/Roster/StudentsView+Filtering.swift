import SwiftUI
import CoreData

// MARK: - The roster, derived once per render

/// Everything the Students screen draws from, built once per body pass from
/// the live roster and the view model's signals.
struct RosterSnapshot {
    /// Enrolled, visible children in the selected school year, in the active sort.
    let enrolled: [CDStudent]
    /// `enrolled` narrowed by the search.
    let shown: [CDStudent]
    /// Former students (withdrawn or transferred) matching the search.
    let former: [CDStudent]
    /// Every former student, for the link to them.
    let formerCount: Int
    /// The header's and the level filter's numbers.
    let counts: RosterCounts
}

extension StudentsView {

    /// The class in name order, every level: the pills page has no filter or
    /// sort of its own (students pills, 2026-12-12), only the search.
    func makeSnapshot() -> RosterSnapshot {
        let all = uniqueStudents

        // School-year lens: scope the roster to students active in the selected
        // year (no-op when the lens is "All years"). Former students are unaffected.
        var enrolled = StudentsViewModel.filteredStudents(all, filter: .all, sortOrder: .alphabetical)
        if let range = dependencies.schoolYearStore.activeRange {
            enrolled = enrolled.filter { $0.isActive(in: range) }
        }

        let shown = StudentsViewModel.filteredStudents(
            enrolled, filter: .all, sortOrder: .alphabetical, searchString: searchText
        )
        let former = StudentsViewModel.filteredStudents(
            all, filter: .all, sortOrder: .alphabetical, searchString: searchText, former: true
        )
        let formerCount = searchText.trimmed().isEmpty
            ? former.count
            : all.uniqueByID.count { $0.hasLeft() }

        return RosterSnapshot(
            enrolled: enrolled, shown: shown, former: former, formerCount: formerCount,
            counts: viewModel.counts(for: enrolled)
        )
    }
}
