// UpNextStudentFilter.swift
// Danny 2026-12-16: "I'd like a filter by student." The Up next page can
// show one child's lessons only (List, Calendar and Children alike). The
// list underneath stays whole: the filter only hides rows, and a drag made
// while filtered is turned back into a move on the whole list, so the
// order of the lessons that are hidden doesn't change.

import Foundation

nonisolated enum UpNextStudentFilter {

    /// Every child on the list, by name: the filter's choices.
    static func children(in list: UpNextRunningList) -> [(id: String, name: String)] {
        Set(list.rows.flatMap(\.children))
            .map { (id: $0, name: list.names[$0] ?? "A child") }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The indexes in `list.rows` of the rows that have `child` (all rows for nil).
    static func indexes(of child: String?, in list: UpNextRunningList) -> [Int] {
        guard let child = child?.uppercased() else { return Array(list.rows.indices) }
        return list.rows.indices.filter { list.rows[$0].children.contains(child) }
    }

    /// `list` with only `child`'s lessons (the whole list for nil). "Today
    /// probably ends here" stays above the first of hers that didn't fit.
    static func list(_ list: UpNextRunningList, only child: String?) -> UpNextRunningList {
        guard child != nil else { return list }
        let kept = indexes(of: child, in: list)
        var result = list
        result.rows = kept.map { list.rows[$0] }
        result.firstDayEndsBefore = list.firstDayEndsBefore.map { end in kept.filter { $0 < end }.count }
        return result
    }

    /// A drag on the filtered list (`source`, `destination` count the shown
    /// rows) as the same drag on the whole list: the dragged lessons go just
    /// above the shown lesson they were dropped on, or just below the last
    /// shown lesson when dropped at the end.
    static func wholeListMove(
        from source: IndexSet, to destination: Int, shown: [Int]
    ) -> (source: IndexSet, destination: Int)? {
        let wholeSource = IndexSet(source.compactMap { shown.indices.contains($0) ? shown[$0] : nil })
        guard !wholeSource.isEmpty, let last = shown.last else { return nil }
        let wholeDestination = shown.indices.contains(destination) ? shown[destination] : last + 1
        return (wholeSource, wholeDestination)
    }
}
