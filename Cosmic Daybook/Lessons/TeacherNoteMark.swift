//
//  TeacherNoteMark.swift
//  Cosmic Daybook
//
//  Marks a lesson as a note for the guide, or back as a lesson (schema 26;
//  plan "Library essentials", Step 3, decision 1). A note is read, never
//  given: no record, plan, picker, grid or count includes it
//  (`CDLesson.isGivable`). The flag on the lesson (`isTeacherNote`) is what
//  this build reads; the Up next ledger's Not a lesson mark is kept in step
//  with it once the lesson is saved, so an older build on another device
//  skips the same notes and an unmarked lesson isn't still skipped through
//  the ledger. Settings › Up next's Not a lesson toggle and MCP
//  `update_lesson`'s `is_teacher_note` both write through here.
//

import CoreData
import Foundation

enum TeacherNoteMark {

    /// Whether the lesson is a note: its flag, or an Up next mark made
    /// before the launch pass turned the marks into the flag.
    static func isNote(_ lesson: CDLesson, ledger: UpNextLedger = .synced) -> Bool {
        lesson.isTeacherNote || lesson.id.map { ledger.notALessons.contains($0.uuidString) } == true
    }

    /// Marks the lesson a note, or a lesson again, in its context. Returns
    /// whether anything is to change: the flag, or the ledger's mark, which
    /// `keepLedgerInStep` writes once the caller has saved the lesson (a
    /// failed save then leaves both as they were).
    static func set(_ isNote: Bool, on lesson: CDLesson, ledger: UpNextLedger = .synced) -> Bool {
        let ledgerDiffers = lesson.id.map { ledger.notALessons.contains($0.uuidString) != isNote } ?? false
        guard lesson.isTeacherNote != isNote else { return ledgerDiffers }
        lesson.isTeacherNote = isNote
        return true
    }

    /// The Up next ledger's Not a lesson mark, set to match a saved flag.
    static func keepLedgerInStep(_ isNote: Bool, lessonID: UUID?, ledger: UpNextLedger = .synced) {
        guard let id = lessonID?.uuidString, ledger.notALessons.contains(id) != isNote else { return }
        ledger.setNotALesson(isNote, lessonID: id)
    }
}
