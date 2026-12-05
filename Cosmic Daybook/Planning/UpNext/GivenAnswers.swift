//
//  GivenAnswers.swift
//  Cosmic Daybook
//
//  What the Given sheet holds while it is open (`GivenSheet`), apart from
//  the view: each child's outcome, the Practising and Mastered chips, the
//  answers to earlier practice and the note. Kept here so the defaults (Had
//  it, Absent from attendance, Practising off) and the big-group line are
//  tested without drawing the sheet.
//

import CoreData
import Foundation

/// A piece of earlier open practice on the strand, shown under a child.
struct UpNextEarlierPractice: Identifiable, Hashable {
    var id: String { workObjectID.uriRepresentation().absoluteString }
    let workObjectID: NSManagedObjectID
    /// The lesson it practices, or the work's own title.
    let title: String
}

struct GivenAnswers: Equatable {
    /// child id (a student id string) → outcome.
    var outcomes: [String: LessonOutcome] = [:]
    var practising: Set<String> = []
    var mastered: Set<String> = []
    /// `UpNextEarlierPractice.id` → answer.
    var earlierPractice: [String: PracticeAnswer] = [:]
    var note = ""

    init() {}

    /// Everyone Had it, except the children attendance marks absent.
    init(_ children: [UpNextRecordChild]) {
        for child in children {
            outcomes[child.id] = child.isAbsent ? .absent : .hadIt
        }
    }

    /// The Day chip moved: a child absent only on the day left goes back to
    /// Had it, and one absent only on the day chosen becomes Absent (losing
    /// her chips). Answers the guide gave by hand otherwise stay.
    mutating func switchDay(toOther onOtherDay: Bool, _ children: [UpNextRecordChild]) {
        for child in children where child.isAbsent != child.isAbsentOnOtherDay {
            let absentNow = onOtherDay ? child.isAbsentOnOtherDay : child.isAbsent
            if absentNow {
                outcomes[child.id] = .absent
                practising.remove(child.id)
                mastered.remove(child.id)
            } else if outcomes[child.id] == .absent {
                outcomes[child.id] = .hadIt
            }
        }
    }

    func outcome(of child: UpNextRecordChild) -> LessonOutcome {
        outcomes[child.id] ?? (child.isAbsent ? .absent : .hadIt)
    }

    /// Whether a child carries a chip or an answer that sets her apart in a big group.
    func isMarked(_ child: UpNextRecordChild) -> Bool {
        practising.contains(child.id) || mastered.contains(child.id)
            || child.earlierPractice.contains { earlierPractice[$0.id] != nil }
    }

    func anyoneHadIt(_ children: [UpNextRecordChild]) -> Bool {
        children.contains { outcome(of: $0).isRecorded }
    }

    // MARK: - Everyone

    /// Sets every child who is here (not absent) to `outcome`; absent ones stay absent.
    mutating func setEveryone(_ outcome: LessonOutcome, _ children: [UpNextRecordChild]) {
        for child in children where self.outcome(of: child) != .absent {
            outcomes[child.id] = outcome
        }
    }

    func everyonePractising(_ children: [UpNextRecordChild]) -> Bool {
        let here = children.filter { outcome(of: $0).isRecorded }
        return !here.isEmpty && here.allSatisfy { practising.contains($0.id) }
    }

    mutating func setEveryonePractising(_ on: Bool, _ children: [UpNextRecordChild]) {
        for child in children where outcome(of: child).isRecorded {
            if on { practising.insert(child.id) } else { practising.remove(child.id) }
        }
    }

    /// "Everyone had it · 17 here, 1 absent".
    func bigGroupLine(_ children: [UpNextRecordChild]) -> String {
        let absent = children.filter { outcome(of: $0) == .absent }.count
        let notReady = children.filter { outcome(of: $0) == .notReady }.count
        let here = children.count - absent
        var line = notReady == 0 ? "Everyone had it" : "\(here - notReady) had it"
        line += " · \(here) here"
        if absent > 0 { line += ", \(absent) absent" }
        if notReady > 0 { line += ", \(notReady) not ready" }
        return line
    }

    // MARK: - Done

    /// What Done sends to `UpNextTodayModel.record`.
    func recording(_ children: [UpNextRecordChild], on day: Date?) -> UpNextRecording {
        var recording = UpNextRecording(day: day, note: note)
        let practices = Dictionary(
            children.flatMap(\.earlierPractice).map { ($0.id, $0.workObjectID) },
            uniquingKeysWith: { first, _ in first }
        )
        for child in children {
            let outcome = outcome(of: child)
            recording.outcomes[child.id] = outcome == .hadIt && practising.contains(child.id) ? .practising : outcome
            if outcome.isRecorded, mastered.contains(child.id) { recording.mastered.insert(child.id) }
        }
        for (id, answer) in earlierPractice {
            if let objectID = practices[id] { recording.earlierPractice[objectID] = answer }
        }
        return recording
    }
}
