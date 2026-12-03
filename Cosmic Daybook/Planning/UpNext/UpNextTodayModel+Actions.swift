//
//  UpNextTodayModel+Actions.swift
//  Cosmic Daybook
//
//  Given, Not ready and Not today on Today's lesson rows.
//
//  - Given opens the record sheet on any planned lesson, in the line or not
//    (an adolescent lesson too; Danny, 2026-12-02). Its Done records the
//    lesson for the children on the plan who had it (`PresentationRecorder`,
//    as the presentation sheet does) and applies each child's choice
//    (`PresentationSessionCommit`). A child attendance marks absent is not
//    recorded and not marked Not ready: she stays planned. Only children in
//    the line's pick get ledger marks and `UpNextYearPlanFollow`.
//  - Not ready and Not today (rows with a pick) take a child off today's lesson.
//
//  A child comes off a plan only when Up next wrote that plan this morning.
//  A plan Danny made himself is never changed: the mark is kept and the
//  plan stays where it is. A plan Up next made that is left with nobody goes
//  back to the Inbox (unscheduled, not discarded), where tomorrow's write
//  picks it up again.
//

import CoreData
import Foundation

/// What Done on the record sheet sends: each child's choice and the words.
struct UpNextRecording {
    /// child (a student id string) → her choice.
    var choices: [String: UpNextRecordChoice]
    var note = ""
    var followUpTitle = ""

    /// Where the sheet's note goes: true saves it as a quick note tagged
    /// "to fill in" (`QuickNote.save`), which the 3:45 end-of-day chat picks
    /// up; false saves it as the group's note on the presentation. The quick
    /// note is a default Danny hasn't confirmed yet (plan "One lesson list
    /// on Today"); flip this one line to switch.
    static let notesAreQuickNotes = true
}

/// One lesson the record sheet records: any planned lesson on Today, with
/// its Up next card when it has one.
struct UpNextGiven: Identifiable, Hashable {
    var id: String { planObjectID.uriRepresentation().absoluteString }
    let planObjectID: NSManagedObjectID
    let lessonID: String
    let lessonName: String
    /// "Geometry · Morning", or nil for a lesson outside the line.
    let header: String?
    let children: [UpNextRecordChild]
    /// The pick it stands for, when Up next picked it today.
    let card: UpNextTodayModel.Card?
}

/// One child on the record sheet.
struct UpNextRecordChild: Identifiable, Hashable {
    /// Her student id, as a string.
    let id: String
    let name: String
    let checkFirst: String?
    /// Marked absent today: not recorded, stays planned.
    let isAbsent: Bool
}

/// One child's choice on the record sheet.
enum UpNextRecordChoice: String, CaseIterable, Identifiable, Sendable {
    case practice, followUp, nothing, notReady

    var id: String { rawValue }

    var title: String {
        switch self {
        case .practice: "Practice"
        case .followUp: "Follow-up"
        case .nothing: "Nothing"
        case .notReady: "Not ready"
        }
    }

    /// What the presentation sheet's commit writes for it; nil for Not ready,
    /// who isn't recorded.
    var decision: CaptureFollowUp? {
        switch self {
        case .practice: .practice
        case .followUp: .followUpWork
        case .nothing: .readyForNextLesson
        case .notReady: nil
        }
    }
}

extension UpNextTodayModel {

    enum ActionError: LocalizedError {
        case noPlan, nobodyHadIt, everyoneAbsent, saveFailed

        var errorDescription: String? {
            switch self {
            case .noPlan: "This lesson isn't on the calendar yet. Try again in a moment."
            case .nobodyHadIt: "Choose at least one child who had the lesson, or use Not ready."
            case .everyoneAbsent: "Everyone on this lesson is absent today, so nothing was recorded. It stays planned."
            case .saveFailed: "Couldn't save the change. Try again."
            }
        }
    }

    private var today: Date? { loaded?.input.today }

    /// Whether Up next wrote this plan today (so it may take a child off it).
    func isOwnPlan(_ assignment: CDLessonAssignment) -> Bool {
        guard let today, let id = assignment.id?.uuidString else { return false }
        return ledger.written(on: today)?.contains(id) == true
    }

    func plan(for card: Card, in context: NSManagedObjectContext) -> CDLessonAssignment? {
        guard let objectID = card.planObjectID else { return nil }
        return (try? context.existingObject(with: objectID)) as? CDLessonAssignment
    }

    // MARK: - Given

    /// The record sheet's lesson for a planned lesson on Today. Absent is read
    /// for `now`'s day; Done reads it again.
    func given(
        for assignment: CDLessonAssignment, name: (UUID) -> String, checkFirst: [UUID: String] = [:],
        now: Date = Date(), context: NSManagedObjectContext
    ) -> UpNextGiven {
        let card = card(for: assignment)
        let planned = assignment.resolvedStudentIDs
        let day = recordDay(card: card, now: now)
        let absent = PresentationRecorder.absentStudentIDs(on: day, among: Set(planned), context: context)
        let cardChecks = Dictionary(
            (card?.children ?? []).map { ($0.id.uppercased(), $0.checkFirst) }, uniquingKeysWith: { first, _ in first }
        )
        let children = planned.map { id in
            UpNextRecordChild(
                id: id.uuidString, name: name(id),
                checkFirst: checkFirst[id] ?? cardChecks[id.uuidString] ?? nil,
                isAbsent: absent.contains(id)
            )
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let header = card.map { "\($0.pick.subject.title) · \($0.pick.half.title)" }
        return UpNextGiven(
            planObjectID: assignment.objectID, lessonID: assignment.lessonID,
            lessonName: card?.lessonName ?? lessonNames[assignment.lessonID] ?? assignment.lesson?.name ?? "This lesson",
            header: header, children: children, card: card
        )
    }

    /// The day a lesson is recorded on: the line's today for a pick, else
    /// `now`'s day (as "Mark Presented Now" does).
    private func recordDay(card: Card?, now: Date) -> Date {
        if card != nil, let today { return today }
        return calendar.startOfDay(for: now)
    }

    /// Records the lesson for everyone on it who had it and applies their
    /// choices. Not ready children aren't recorded: on Up next's own plan they
    /// come off it and are first in line for it next time; on any other plan
    /// they stay on a plan of their own. Absent children aren't recorded or
    /// marked: they stay planned. Returns the line to show.
    @discardableResult
    func record(
        _ given: UpNextGiven, _ recording: UpNextRecording, now: Date = Date(),
        context: NSManagedObjectContext, saveCoordinator: SaveCoordinator
    ) throws -> String {
        guard let assignment = (try? context.existingObject(with: given.planObjectID)) as? CDLessonAssignment,
              !assignment.isDeleted, let lesson = assignment.lesson else {
            throw ActionError.noPlan
        }
        let card = given.card
        let day = recordDay(card: card, now: now)
        let planned = Set(assignment.resolvedStudentIDs)
        let absent = PresentationRecorder.absentStudentIDs(on: day, among: planned, context: context)
        let notReady = planned.subtracting(absent).filter { recording.choices[$0.uuidString] == .notReady }
        let present = planned.subtracting(absent).subtracting(notReady)
        guard !present.isEmpty else {
            throw absent.isEmpty || !planned.subtracting(absent).isEmpty
                ? ActionError.nobodyHadIt : ActionError.everyoneAbsent
        }
        // Only the line's own children get its marks.
        let inLine = Set((card?.pick.children ?? []).map { $0.uppercased() })
        let ownPlan = card != nil && isOwnPlan(assignment)
        if ownPlan, !notReady.isEmpty {
            // Off Up next's own plan before it is recorded, so no plan is left behind for them.
            remove(Set(notReady.map(\.uuidString)), from: assignment, in: context)
            guard context.safeSave() else { throw ActionError.saveFailed }
        }

        let recorded = try PresentationRecorder.record(
            assignment, presentIDs: present, on: day, context: context, saveCoordinator: saveCoordinator
        )
        var decisions: [UUID: CaptureFollowUp] = [:]
        for id in present {
            decisions[id] = recording.choices[id.uuidString]?.decision ?? .readyForNextLesson
        }
        let note = recording.note.trimmingCharacters(in: .whitespacesAndNewlines)
        var input = PresentationSessionCommit.Input(
            assignment: assignment, lesson: lesson, studentIDs: Array(present),
            groupNote: UpNextRecording.notesAreQuickNotes ? "" : note,
            childNotes: [:], decisions: decisions, allDecisions: decisions, checkIn: .nextWorkCycle,
            lessons: DataQueryService(context: context).fetchAllLessons()
        )
        input.alsoReady = Set(decisions.filter { $0.value.createsWork }.map(\.key))
        input.followUpDetail = recording.followUpTitle
        do {
            _ = try PresentationSessionCommit.apply(input, context: context, saveCoordinator: saveCoordinator)
        } catch {
            // All or nothing: a recording without its choices is not what Done promised.
            try? ImmediatePresentationRecordingService.undo(
                recorded.undoToken, context: context, saveCoordinator: saveCoordinator
            )
            throw error
        }
        var noteSaved = true
        if UpNextRecording.notesAreQuickNotes, !note.isEmpty {
            noteSaved = QuickNote.save(
                text: note, presentation: assignment, students: Array(present), context: context, now: now
            ) != nil
        }
        // The lesson just given, for File › Quick Note on the Lesson.
        LessonQuickNoteTarget.shared.lastGivenID = assignment.id

        if let card, !isSuspended {
            for child in notReady where inLine.contains(child.uuidString) {
                ledger.markNotReady(childID: child.uuidString, lessonID: card.pick.lessonID, on: day)
            }
            for child in card.pick.children where !absent.contains(where: { $0.uuidString == child.uppercased() }) {
                UpNextYearPlanFollow.follow(
                    childID: child, lessonID: card.pick.lessonID, on: day,
                    notReady: notReady.contains { $0.uuidString == child.uppercased() }, in: context
                )
            }
        }
        if context.hasChanges { _ = context.safeSave() }
        let names = Dictionary(given.children.map { ($0.id.uppercased(), $0.name) }, uniquingKeysWith: { first, _ in first })
        let line = Self.recordedLine(
            given.lessonName, present: present.count, notReady: notReady.count,
            absent: absent.compactMap { names[$0.uuidString] }.sorted(), inLine: card != nil
        ) + (noteSaved ? "" : " The note couldn't be saved. Add it again from the lesson.")
        if isActive, !isSuspended { refresh(context: context) }
        return line
    }

    static func recordedLine(
        _ lessonName: String, present: Int, notReady: Int, absent: [String], inLine: Bool
    ) -> String {
        var line = "\(lessonName) recorded for \(UpNextWords.count(present, "child", "children"))."
        if notReady > 0 {
            line += inLine
                ? " \(UpNextWords.count(notReady, "child", "children")) not ready: first in line for it next time."
                : " \(UpNextWords.count(notReady, "child", "children")) not ready: still planned for it."
        }
        if !absent.isEmpty {
            let verb = absent.count == 1 ? "was absent and stays" : "were absent and stay"
            line += " \(PresentationSessionSummary.list(absent)) \(verb) planned."
        }
        return line
    }

    // MARK: - Not ready, Not today

    /// Takes children off today's lesson before it is given. Not ready keeps
    /// a dated mark (twice on one lesson raises a question); Not today only
    /// skips them today.
    func takeOff(
        _ children: Set<String>, from card: Card, notReady: Bool, context: NSManagedObjectContext
    ) throws {
        guard let today, !children.isEmpty else { return }
        for child in children {
            if notReady {
                ledger.markNotReady(childID: child, lessonID: card.pick.lessonID, on: today)
                UpNextYearPlanFollow.follow(
                    childID: child, lessonID: card.pick.lessonID, on: today, notReady: true, in: context
                )
            } else {
                ledger.setNotToday(true, childID: child, on: today)
            }
        }
        var planStays = false
        if let assignment = plan(for: card, in: context) {
            if isOwnPlan(assignment) {
                remove(children, from: assignment, in: context)
            } else {
                planStays = true
            }
        }
        guard !context.hasChanges || context.safeSave() else { throw ActionError.saveFailed }
        let who = PresentationSessionSummary.list(children.compactMap { names[$0] }.sorted())
        let what = notReady ? "isn't ready for" : "skips"
        let plural = children.count > 1 ? (notReady ? "aren't ready for" : "skip") : what
        message = "\(who) \(plural) \(card.lessonName) today."
            + (planStays ? " Your plan stays on the calendar." : "")
        refresh(context: context)
    }

    /// Undoes a Not today mark.
    func backToday(_ child: String, context: NSManagedObjectContext) {
        guard let today else { return }
        ledger.setNotToday(false, childID: child, on: today)
        refresh(context: context)
    }

    // MARK: - Plans

    /// Takes children off a plan Up next made; one left with nobody goes back
    /// to the Inbox.
    private func remove(
        _ children: Set<String>, from assignment: CDLessonAssignment, in context: NSManagedObjectContext
    ) {
        let remaining = assignment.studentIDs.filter { !children.contains($0.uppercased()) }
        if remaining.isEmpty {
            assignment.unschedule()
            if let id = assignment.id?.uuidString { ledger.setReturned(true, planID: id) }
        } else {
            PresentationRecordCleanup.removeStudents(children, from: assignment, in: context)
            assignment.studentIDs = remaining
            assignment.modifiedAt = Date()
        }
    }
}
