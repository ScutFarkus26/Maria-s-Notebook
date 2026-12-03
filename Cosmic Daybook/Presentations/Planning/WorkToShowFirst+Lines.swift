// WorkToShowFirst+Lines.swift
// The practice warnings' words on screen (plan "Cut unused features and close
// the lesson loop", Phase 4): "Practicing The Distributive Law" beside a child
// in a picker, "Check first: The Distributive Law practice" beside a child on
// Today's lesson rows. Chat words its own (`MCPNotebookTools+PracticeWarnings`).

import Foundation

extension WorkToShowFirst {

    /// What one child is still practicing, for her picker row:
    /// "Practicing The Distributive Law", "Practicing The Distributive Law and
    /// 1 more". Nil with nothing open. One lesson is named once, however many
    /// pieces of work she has on it.
    static func practicingLine(_ items: [Item]) -> String? {
        let lessons = lessonNames(items)
        guard let first = lessons.first else { return nil }
        return lessons.count == 1 ? "Practicing \(first)" : "Practicing \(first) and \(lessons.count - 1) more"
    }

    /// What one child should be checked on before the lesson, for a line
    /// beside her name on Today and the Up next record: "Check first: Bead
    /// Frame practice" (or "… work" for follow-up work). Her first open item
    /// in sequence order; nil with nothing open.
    static func checkFirstLine(_ items: [Item]) -> String? {
        guard let first = items.first else { return nil }
        let kind = first.work.kind == .practiceLesson ? "practice" : "work"
        return "Check first: \(first.lessonName) \(kind)"
    }

    /// The earlier lessons in `items`, in their order, each once.
    private static func lessonNames(_ items: [Item]) -> [String] {
        var seen = Set<String>()
        return items.compactMap { item in seen.insert(item.lessonID).inserted ? item.lessonName : nil }
    }
}
