//
//  UpNextPlanner+Why.swift
//  Cosmic Daybook
//
//  The Why line on each Up next lesson (plan "Up next rules in Settings",
//  step 6): "Naomi waited longest (4 days); Math was her oldest strand; Ora
//  and Leah were ready." Words only: it never changes a pick.
//

import Foundation

nonisolated extension UpNextPlanner {
    static let wholeClassWhy = "Whole class for now: everyone here who hasn't had it."
    static let bigGroupWhy = "Most of the class was due for it, so it's one big group."

    /// Why the lead's lesson was chosen, and who joined her; `special`, a
    /// special case's words ("Ruth goes first: move up in Geometry"), last.
    func why(
        lead: String, choice: Candidate, options: [Candidate], group: [Candidate], on date: Date,
        adding special: String? = nil
    ) -> String {
        let name = names[lead] ?? "She"
        var parts: [String] = []
        if choice.lastAnyDay == .distantPast {
            parts.append("\(name) hasn't had a lesson yet")
        } else {
            let days = max(0, Int((date.timeIntervalSince(choice.lastAnyDay) + 3600) / 86_400))
            let since = pastChildLimit(choice.lastAnyDay, on: date) ? "was past the limit" : "waited longest"
            parts.append("\(name) \(since) (\(days == 1 ? "1 day" : "\(days) days"))")
        }
        let strand = input.lessons[choice.lessonID]?.strand.sequence ?? choice.subject.title
        let oldest = options.map { wait($0, on: date) }.max() ?? 0
        if wait(choice, on: date) >= oldest {
            parts.append("\(strand) was her oldest strand")
        } else if group.count > 1 {
            parts.append("\(strand) made a group")
        } else {
            parts.append("\(strand) was next for her")
        }
        let others = group.map(\.child).filter { $0 != lead }.map { names[$0] ?? "a classmate" }
        if !others.isEmpty {
            parts.append(others.formatted(.list(type: .and)) + (others.count == 1 ? " was" : " were") + " ready")
        }
        if let special { parts.append(special) }
        return parts.joined(separator: "; ") + "."
    }
}
