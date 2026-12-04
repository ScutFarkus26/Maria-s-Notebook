//
//  LessonMergeService+Report.swift
//  Cosmic Daybook
//
//  A merge plan in plain words, child by child: what moves, which children
//  have records on both lessons (both are kept), and what else changes.
//  The dry run's whole answer, and the receipt of a real run.
//

import Foundation

nonisolated extension LessonMergeService.Plan {

    var report: String {
        var lines = ["Merge \(retiredLabel) into \(keptLabel)."]
        let keptID = LibraryCensus.normalized(self.keptID)
        let dropped = moving.filter { $0.kind.heldByLesson && $0.recordID == keptID }
        let moves = moving.filter { !($0.kind.heldByLesson && $0.recordID == keptID) }
        lines.append(moves.isEmpty
            ? "No records point at the retired lesson; only the lesson itself is retired."
            : "\(moves.count.formatted()) record(s) move to the kept lesson:")
        lines += childLines(moves)
        let others = moves.filter(\.childIDs.isEmpty)
        if !others.isEmpty { lines.append("- Not about a child: " + Self.counts(others)) }
        if !dropped.isEmpty {
            lines.append("\(dropped.count.formatted()) link(s) from the kept lesson to the retired one are dropped, "
                + "as they would point the kept lesson at itself.")
        }
        lines.append("The retired lesson isn't deleted: it moves to \"\(LessonRetirement.strandName)\" in its "
            + "area, out of the library, pickers and Up next, and its old links open the kept lesson.")
        lines += notes
        return lines.joined(separator: "\n")
    }

    private func childLines(_ moves: [LibraryCensus.Row]) -> [String] {
        var byChild: [String: [LibraryCensus.Row]] = [:]
        for row in moves { for child in row.childIDs { byChild[child, default: []].append(row) } }
        var onKept: [String: Set<LibraryCensus.Kind>] = [:]
        for row in alreadyOnKept { for child in row.childIDs { onKept[child, default: []].insert(row.kind) } }
        return byChild
            .map { (name: childNames[$0.key] ?? "a child no longer listed", child: $0.key, rows: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            .map { entry in
                var line = "- \(entry.name): " + Self.counts(entry.rows)
                let both = Set(entry.rows.map(\.kind)).intersection(onKept[entry.child] ?? [])
                if !both.isEmpty {
                    let kinds = both.sorted().map(\.label).joined(separator: ", ")
                    line += ". Also has \(kinds) on the kept lesson; both are kept"
                }
                return line + "."
            }
    }

    /// "2 presentation records, 1 work".
    static func counts(_ rows: [LibraryCensus.Row]) -> String {
        var byKind: [LibraryCensus.Kind: Int] = [:]
        for row in rows { byKind[row.kind, default: 0] += 1 }
        return byKind.sorted { $0.key < $1.key }.map { kind, count in
            guard count == 1 else { return "\(count.formatted()) \(kind.label)" }
            // "a work check-in" → "1 work check-in".
            return "1 " + (kind.singular.split(separator: " ", maxSplits: 1).last.map(String.init) ?? kind.singular)
        }.joined(separator: ", ")
    }
}
