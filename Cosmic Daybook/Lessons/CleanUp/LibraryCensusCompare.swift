//
//  LibraryCensusCompare.swift
//  Cosmic Daybook
//
//  Two censuses side by side (plan "Library clean-up, safely", safeguard 2):
//  every record before is found after, unchanged or moved to the lesson the
//  mapping says (retired lesson id → kept lesson id), with the same
//  children, date and state. Anything else is a problem: a record missing,
//  a new one, one moved somewhere not planned, or one whose children, date
//  or state changed. Each child's totals, kind by kind, must match too.
//
//  Planned, and not problems: the merged-away lesson reading as retired and
//  forwarding to the kept one; two links that become one (a story that
//  named both twins); and a lesson-to-lesson link that would point the kept
//  lesson at itself, which the merge drops.
//

import Foundation

nonisolated enum LibraryCensusCompare {

    enum ProblemKind: String, Codable, Sendable {
        case missing, new, movedNotPlanned, childrenChanged, dateChanged, stateChanged, totalsDiffer
    }

    struct Problem: Codable, Sendable, Equatable {
        var kind: ProblemKind
        var detail: String
    }

    struct Outcome: Codable, Sendable, Equatable {
        var recordsBefore = 0
        var unchanged = 0
        var movedAsPlanned = 0
        /// Two links that became one, or a link dropped because it would
        /// have pointed a lesson at itself.
        var joinedOrDropped = 0
        var lessonsRetired = 0
        var problems: [Problem] = []

        var isClean: Bool { problems.isEmpty }

        var summary: String {
            guard isClean else {
                let shown = problems.prefix(60).map { "- " + $0.detail }
                let more = problems.count > 60 ? ["- …and \((problems.count - 60).formatted()) more."] : []
                return (["\(problems.count.formatted()) problem(s) found:"] + shown + more).joined(separator: "\n")
            }
            var parts = ["\(unchanged.formatted()) unchanged"]
            if movedAsPlanned > 0 { parts.append("\(movedAsPlanned.formatted()) moved as planned") }
            if joinedOrDropped > 0 {
                parts.append("\(joinedOrDropped.formatted()) lesson link(s) joined or dropped as planned")
            }
            if lessonsRetired > 0 { parts.append("\(lessonsRetired.formatted()) lesson(s) retired as planned") }
            return "All \(recordsBefore.formatted()) records accounted for: " + parts.joined(separator: ", ") + "."
        }
    }

    // MARK: - Comparing

    static func compare(
        before: LibraryCensus, after: LibraryCensus, mapping: [String: String] = [:]
    ) -> Outcome {
        var work = Work(before: before, after: after, mapping: mapping)
        // What stays put first, so a moved link that joins one already there
        // counts as joined, whatever order the rows sort in.
        let staying = before.rows.filter { work.destination($0.lessonID) == $0.lessonID }
        let moving = before.rows.filter { work.destination($0.lessonID) != $0.lessonID }
        for row in staying + moving { work.match(row) }
        work.reportUnmatched()
        work.compareTotals()
        return work.outcome
    }

    private struct Work {
        let before: LibraryCensus
        let after: LibraryCensus
        let mapping: [String: String]
        let afterByKey: [String: LibraryCensus.Row]
        let afterByRecord: [String: [LibraryCensus.Row]]
        var matched: Set<String> = []
        var outcome = Outcome()
        /// Child → kind → the rows expected after, by key.
        var expected: [String: [LibraryCensus.Kind: Set<String>]] = [:]

        init(before: LibraryCensus, after: LibraryCensus, mapping: [String: String]) {
            self.before = before
            self.after = after
            self.mapping = Dictionary(
                mapping.map { (LibraryCensus.normalized($0.key), LibraryCensus.normalized($0.value)) },
                uniquingKeysWith: { first, _ in first }
            )
            afterByKey = Dictionary(after.rows.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
            afterByRecord = Dictionary(grouping: after.rows, by: \.recordKey)
            outcome.recordsBefore = before.rows.count
        }

        /// The lesson `id` ends up as: followed through the mapping.
        func destination(_ id: String) -> String {
            var current = id
            var seen: Set<String> = []
            while let next = mapping[current], seen.insert(current).inserted { current = next }
            return current
        }

        mutating func match(_ row: LibraryCensus.Row) {
            if row.kind == .lesson { return matchLesson(row) }
            let target = destination(row.lessonID)
            let moved = target != row.lessonID
            if moved, row.kind.heldByLesson, row.recordID == target {
                outcome.joinedOrDropped += 1
                return
            }
            var expectedRow = row
            expectedRow.lessonID = target
            for child in row.childIDs { expected[child, default: [:]][row.kind, default: []].insert(expectedRow.key) }
            guard let found = afterByKey[expectedRow.key] else {
                let elsewhere = (afterByRecord[row.recordKey] ?? []).first { !matched.contains($0.key) }
                if let elsewhere {
                    problem(.movedNotPlanned, row, "now on \(lessonName(elsewhere.lessonID))")
                } else {
                    problem(.missing, row, moved ? "not found on \(lessonName(target))" : "not found after")
                }
                return
            }
            let alreadyMatched = !matched.insert(found.key).inserted
            guard checkSame(row, found) else { return }
            if alreadyMatched {
                outcome.joinedOrDropped += 1
            } else if moved {
                outcome.movedAsPlanned += 1
            } else {
                outcome.unchanged += 1
            }
        }

        private mutating func matchLesson(_ row: LibraryCensus.Row) {
            guard let found = afterByKey[row.key] else { return problem(.missing, row, "the lesson is gone") }
            matched.insert(found.key)
            if destination(row.lessonID) != row.lessonID {
                guard found.state == "retired" else {
                    return problem(.stateChanged, row, "should read as retired, reads as \(found.state)")
                }
                outcome.lessonsRetired += 1
            } else if found.state != row.state {
                problem(.stateChanged, row, "was \(row.state), now \(found.state)")
            } else {
                outcome.unchanged += 1
            }
        }

        private mutating func checkSame(_ row: LibraryCensus.Row, _ found: LibraryCensus.Row) -> Bool {
            if found.childIDs != row.childIDs {
                problem(.childrenChanged, row, "was about \(names(row.childIDs)), now \(names(found.childIDs))")
                return false
            }
            if found.date != row.date {
                problem(.dateChanged, row, "dated \(row.date.isEmpty ? "no date" : row.date), now \(found.date)")
                return false
            }
            if found.state != row.state {
                problem(.stateChanged, row, "was \(row.state.isEmpty ? "blank" : row.state), now \(found.state)")
                return false
            }
            return true
        }

        mutating func reportUnmatched() {
            for row in after.rows where !matched.contains(row.key) {
                // The merged-away lesson's forward to the lesson it went into.
                if row.kind == .forwarding, mapping[row.recordID] != nil, destination(row.recordID) == row.lessonID {
                    continue
                }
                problem(.new, row, "wasn't there before")
            }
        }

        mutating func compareTotals() {
            for (child, kinds) in expected.sorted(by: { $0.key < $1.key }) {
                for (kind, keys) in kinds.sorted(by: { $0.key < $1.key }) {
                    let now = after.totalsByChild[child]?[kind.rawValue] ?? 0
                    guard now != keys.count else { continue }
                    let who = after.childNames[child] ?? before.childNames[child] ?? "a child"
                    outcome.problems.append(Problem(kind: .totalsDiffer, detail:
                        "\(who): \(keys.count.formatted()) \(kind.label) expected, \(now.formatted()) found."))
                }
            }
        }

        private mutating func problem(_ kind: ProblemKind, _ row: LibraryCensus.Row, _ what: String) {
            let lead: String = switch kind {
            case .missing: "Missing"
            case .new: "New"
            case .movedNotPlanned: "Moved, not as planned"
            case .childrenChanged: "Children changed"
            case .dateChanged: "Date changed"
            case .stateChanged: "State changed"
            case .totalsDiffer: "Totals differ"
            }
            let about = row.childIDs.isEmpty ? "" : " for \(names(row.childIDs))"
            let detail = "\(lead): \(row.kind.singular)\(about) on \(lessonName(row.lessonID)) — \(what)."
            outcome.problems.append(Problem(kind: kind, detail: detail))
        }

        private func lessonName(_ id: String) -> String {
            after.lessonNames[id] ?? before.lessonNames[id] ?? "a lesson not in the notebook (\(id))"
        }

        private func names(_ ids: [String]) -> String {
            guard !ids.isEmpty else { return "no child" }
            return ids.map { after.childNames[$0] ?? before.childNames[$0] ?? "a child no longer listed" }
                .sorted().joined(separator: ", ")
        }
    }
}
