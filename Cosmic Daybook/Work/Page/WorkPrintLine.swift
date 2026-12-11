// WorkPrintLine.swift
// The words for each item on the printed work list (plan "Work page", step
// 5, still to be built). Danny, 2026-12-10, 11:00 PM: one line per item that
// the assistant can read aloud to the child as is: a small grey "Practice ·"
// or "Follow-up ·", the bold nickname (what the children call the lesson,
// "Racks and tubes"), a colon, and a short instruction to the child ("do a
// problem and write down what you used."). The nickname and the instruction
// are the lesson's (`CDLesson.nickname`, `practiceLine`, schema 29); a
// work item without both prints its own title.

import CoreData
import Foundation

enum WorkPrintLine {
    /// The printed line's two parts: the bold words and what follows the
    /// colon. Some work points at a lesson that doesn't match it (Danny,
    /// 2026-12-10), so a follow-up, or practice whose lesson lacks either
    /// word, prints its own title. A per-item plain title, when there is one
    /// (not stored yet: it needs its own schema change), will come first.
    static func line(for work: CDWorkModel, lesson: CDLesson?) -> (bold: String, rest: String?) {
        if work.displayKind == .practiceLesson,
           let nickname = lesson?.nickname?.trimmed(), !nickname.isEmpty,
           let practice = lesson?.practiceLine?.trimmed(), !practice.isEmpty {
            return (nickname, practice)
        }
        let title = work.title.trimmed()
        return (title.isEmpty ? (lesson?.name.trimmed() ?? "") : title, nil)
    }
}
