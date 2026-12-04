//
//  MCPNotebookTools+StudentNames.swift
//  Cosmic Daybook
//
//  Which children a name Claude passes could mean, by the same tiers Siri
//  uses (`StudentNameMatcher`): the class first, then children who have
//  left, exact names before sound-alikes (students essentials 2026-12-03,
//  item 1). "Maya" finds Maya in the class, never a Maya who left last
//  year; "Maya Stern", who left, is still found by her full name when no
//  child in the class answers to it, and by her id always.
//

import CoreData
import Foundation

extension MCPNotebookTools {

    /// The children `name` could mean among `students`, best tier only: the
    /// exact tiers (full name, short form, one name, the start of a name)
    /// over the children still in the class (`hasLeft(by:)`), then over
    /// those who have left, then names that sound the same, class first.
    /// Within the tier, a child named exactly as written beats one whose
    /// name only sounds the same. Each child once, in roster order.
    static func studentsMatching(
        _ name: String, among students: [CDStudent], now: Date = Date()
    ) -> [CDStudent] {
        var byID: [UUID: CDStudent] = [:]
        for student in students {
            if let id = student.id, byID[id] == nil { byID[id] = student }
        }
        let current = students.filter { !$0.hasLeft(by: now) }
        let currentIDs = Set(current.compactMap(\.id))
        let found = StudentNameMatcher.matches(
            for: name,
            current: nameCandidates(current),
            former: { nameCandidates(students.filter { $0.id.map { !currentIDs.contains($0) } ?? false }) }
        )
        var seen: Set<UUID> = []
        let children = found.compactMap { candidate in
            seen.insert(candidate.id).inserted ? byID[candidate.id] : nil
        }
        // A tier also brings in names spelled differently that sound the
        // same (Sara with Sarah), for Siri's sake; Claude writes the name, so
        // the child whose name is written exactly that way wins.
        let exact = children.filter { isNamed($0, name) }
        return exact.isEmpty ? children : exact
    }

    /// Whether `name` is one of `student`'s own names as written: her full or
    /// short name, first name, nickname or last name, with or without a
    /// closing period, ignoring case and accents. A match that is only the
    /// start of a name or a sound-alike isn't, and Claude is asked to check.
    static func isNamed(_ student: CDStudent, _ name: String) -> Bool {
        var token = name.folded()
        if token.hasSuffix(".") { token.removeLast() }
        let nickname = (student.nickname ?? "").trimmed()
        var forms = [student.fullName, student.shortName, student.firstName, student.lastName]
        if !nickname.isEmpty { forms += [nickname, "\(nickname) \(student.lastName)"] }
        return forms.contains { $0.folded() == token }
    }

    /// The reply when the one child found only starts or sounds like `name`.
    static func didYouMean(_ student: CDStudent, for name: String) -> MCPToolError {
        MCPToolError(
            "No student is named \"\(name)\". Did you mean \(student.shortName)? Ask the guide, then "
                + "pass that child's full name or the short name shown."
        )
    }

    /// `students` as the name matcher reads them; a child with no id can't
    /// be named.
    static func nameCandidates(_ students: [CDStudent]) -> [StudentNameMatcher.Candidate] {
        students.compactMap { student in
            student.id.map {
                StudentNameMatcher.Candidate(
                    id: $0, firstName: student.firstName, lastName: student.lastName, nickname: student.nickname
                )
            }
        }
    }
}
