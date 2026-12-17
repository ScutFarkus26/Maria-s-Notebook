// LessonReadyCheck+Summary.swift
// The ready check's "why" under "2 of 4 ready", one sentence per reason
// rather than one per child (Danny, 2026-12-16): "None have had Read and
// Recall (the lesson before)." or "Noa A and Etty K missed Read and Recall
// (the lesson before). Leshem P's practice is needed first."

import Foundation

/// Why a child isn't ready, the first that applies (`ReadyCheckChild.reasonKind`).
nonisolated enum ReadyCheckReason: Hashable, Sendable {
    case missedPrevious
    /// Open work marked Needed first; the kind title ("Practice").
    case neededFirst(String)
    /// Open work not marked Needed first; the kind title.
    case openWork(String)
    case shaky

    /// The sentence for the children `names`, out of `total` on the lesson.
    func sentence(for names: [String], of total: Int, previous: String?) -> String {
        let who = PresentationSessionSummary.list(names)
        let one = names.count == 1
        let lesson = previous.map { "\($0) (the lesson before)" } ?? "the lesson before"
        switch self {
        case .missedPrevious:
            if names.count == total, total > 1 {
                return total == 2 ? "Neither has had \(lesson)." : "None have had \(lesson)."
            }
            return "\(who) missed \(lesson)."
        case .neededFirst(let kind):
            return one ? "\(who)'s \(kind.lowercased()) is needed first."
                : "\(who) have \(kind.lowercased()) that's needed first."
        case .openWork(let kind):
            return "\(who) still \(one ? "has" : "have") \(kind.lowercased()) open."
        case .shaky:
            return "\(who) \(one ? "was" : "were") shaky on \(previous ?? "the lesson before")."
        }
    }

    /// Not yet before Almost, for the order of the sentences.
    var order: Int {
        switch self {
        case .missedPrevious: 0
        case .neededFirst: 1
        case .openWork: 2
        case .shaky: 3
        }
    }
}

extension LessonReadyCheck {

    /// The previous lesson's name, from the first child that has one.
    var previousLesson: String? { children.lazy.compactMap(\.previousLesson).first }

    /// Whether every child missed the lesson before: the rows then leave it
    /// out and the summary says it once.
    var everyoneMissedPrevious: Bool {
        !exempt && children.count > 1 && children.allSatisfy { !$0.hadPrevious }
    }

    /// One sentence per reason, the children named together.
    var reasons: String {
        var groups: [ReadyCheckReason: [String]] = [:]
        for child in children {
            if let kind = child.reasonKind(exempt: exempt) { groups[kind, default: []].append(child.name) }
        }
        return groups
            .sorted { ($0.key.order, $0.value.first ?? "") < ($1.key.order, $1.value.first ?? "") }
            .map { $0.key.sentence(for: $0.value, of: children.count, previous: previousLesson) }
            .joined(separator: " ")
    }
}
