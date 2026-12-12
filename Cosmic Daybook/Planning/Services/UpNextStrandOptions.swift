//
//  UpNextStrandOptions.swift
//  Cosmic Daybook
//
//  The strands Pick a strand offers a child in a subject. A strand she has
//  finished (every lesson in it on her record; teacher notes are already left
//  out of strands) is not offered. A strand she hasn't started whose first
//  lesson lists a prerequisite in another strand she hasn't had is offered
//  greyed, as "Needs <that strand> first", below the ones she can start.
//
//  Prerequisites are the lessons' own (`CDLesson.prerequisiteLessonIDs`, set
//  on the lesson page or over MCP); the app keeps none between sub-areas, so
//  a strand's prerequisite is its first lesson's. Only prerequisites inside
//  the line's library count, since only those have a strand to name.
//

import Foundation

/// One strand in Pick a strand.
nonisolated struct UpNextStrandOption: Sendable, Hashable, Identifiable {
    let strand: UpNextStrand
    /// The strands she needs first; empty when she can take it.
    let needs: [UpNextStrand]

    var id: String { strand.key }
    var isAvailable: Bool { needs.isEmpty }

    /// "Needs Fractions first", or nil.
    var needsLine: String? {
        guard !needs.isEmpty else { return nil }
        return "Needs \(needs.map(\.sequence).joined(separator: " and ")) first"
    }
}

nonisolated extension UpNextInput {

    /// The strands to offer `child` in `subject`: the ones she can take, then
    /// the ones waiting on a prerequisite, each in album order (the subject's
    /// own area before History, then `strandOrder`; one with no place last,
    /// by name). Finished strands are left out.
    func strandOptions(child: String, subject: UpNextSubject) -> [UpNextStrandOption] {
        let had = Set((given[child] ?? [:]).keys)
        let options: [UpNextStrandOption] = strandLessons.keys
            .filter { strand in subject.areas.contains { $0.caseInsensitiveCompare(strand.area) == .orderedSame } }
            .sorted(by: albumPrecedes(in: subject))
            .compactMap { strand in
                let lessons = strandLessons[strand] ?? []
                guard lessons.contains(where: { !had.contains($0) }) else { return nil }
                return UpNextStrandOption(strand: strand, needs: needsFirst(strand, lessons: lessons, had: had))
            }
        return options.filter(\.isAvailable) + options.filter { !$0.isAvailable }
    }

    /// Album order: the subject's areas in their order, then each strand's
    /// place in its area, then name.
    private func albumPrecedes(in subject: UpNextSubject) -> (UpNextStrand, UpNextStrand) -> Bool {
        let areaRank = { (strand: UpNextStrand) in
            subject.areas.firstIndex { $0.caseInsensitiveCompare(strand.area) == .orderedSame } ?? Int.max
        }
        return { lhs, rhs in
            let (leftArea, rightArea) = (areaRank(lhs), areaRank(rhs))
            if leftArea != rightArea { return leftArea < rightArea }
            let (left, right) = (strandOrder[lhs] ?? Int.max, strandOrder[rhs] ?? Int.max)
            if left != right { return left < right }
            return lhs.sequence.localizedCaseInsensitiveCompare(rhs.sequence) == .orderedAscending
        }
    }

    /// The other strands holding a prerequisite of the strand's first lesson
    /// she hasn't had. A strand she has started needs nothing more.
    private func needsFirst(_ strand: UpNextStrand, lessons: [String], had: Set<String>) -> [UpNextStrand] {
        guard let first = lessons.first, !lessons.contains(where: had.contains) else { return [] }
        var needs: [UpNextStrand] = []
        for prerequisite in prerequisites[first] ?? [] where !had.contains(prerequisite) {
            guard let other = self.lessons[prerequisite]?.strand, other != strand, !needs.contains(other) else {
                continue
            }
            needs.append(other)
        }
        return needs
    }
}
