// UpNextCalendarGroups.swift
// The Calendar's groups lane (Kodesh, Book Club, leaving early): who is in
// each group, by first name. The lane draws each group at its time, full
// width, and a group that starts while another is still showing goes just
// below it (`UpNextGroupsLaneLayout`), so none covers another. Plain, so
// tests can check it.

import Foundation

nonisolated struct UpNextCalendarGroup: Hashable, Sendable {
    var title: String
    var start: Int
    var end: Int
    /// Upper-cased child IDs.
    var children: Set<String>

    /// "Toba, Maya": first names, sorted; a full short name where two
    /// children in the group share a first name.
    func names(_ shortNames: [String: String]) -> [String] {
        let known = children.map { shortNames[$0] }
        let full = known.map { $0 ?? "A child" }
        let first = known.map { name in
            name.map { $0.split(separator: " ").first.map(String.init) ?? $0 } ?? "A child"
        }
        var counts: [String: Int] = [:]
        first.forEach { counts[$0, default: 0] += 1 }
        return zip(full, first)
            .map { counts[$0.1, default: 0] > 1 ? $0.0 : $0.1 }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

nonisolated enum UpNextCalendarGroups {

    /// The day's groups, each once (the same group at the same time gathers
    /// its children), by start. With `within` (the day's start to clean-up),
    /// each is drawn only inside it: a "not available" half or leaving early
    /// runs to noon or midnight and pushed every box after it off the column
    /// (bug hunt 2026-12-15). "Not available" isn't a group and isn't drawn.
    static func layout(_ busy: [UpNextBusy], within day: ClosedRange<Int>? = nil) -> [UpNextCalendarGroup] {
        var merged: [UpNextCalendarGroup] = []
        let shown = busy.compactMap { block -> UpNextBusy? in
            guard let day else { return block }
            guard block.title != "not available" else { return nil }
            var block = block
            block.start = max(block.start, day.lowerBound)
            block.end = min(block.end, day.upperBound)
            return block
        }
        for block in shown where block.end > block.start {
            if let index = merged.firstIndex(where: {
                $0.title == block.title && $0.start == block.start && $0.end == block.end
            }) {
                merged[index].children.formUnion(block.children)
            } else {
                merged.append(UpNextCalendarGroup(
                    title: block.title, start: block.start, end: block.end, children: block.children
                ))
            }
        }
        return merged.sorted { ($0.start, $0.end, $0.title) < ($1.start, $1.end, $1.title) }
    }
}

nonisolated extension UpNextCalendarGroups {
    /// Where each box goes, top to bottom: at its time, or just below the
    /// box before it when that one still shows there.
    static func stackedTops(times: [Double], heights: [Double], gap: Double = 2) -> [Double] {
        var bottom = -Double.infinity
        return zip(times, heights).map { time, height in
            let top = max(time, bottom + gap)
            bottom = top + height
            return top
        }
    }
}
