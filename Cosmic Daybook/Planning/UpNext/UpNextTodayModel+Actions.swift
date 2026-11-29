//
//  UpNextTodayModel+Actions.swift
//  Cosmic Daybook
//
//  The card's buttons.
//
//  - Given opens the record sheet; its Done records the lesson for the
//    children who had it (`PresentationRecorder`, as the presentation sheet
//    does) and applies each child's choice (`PresentationSessionCommit`).
//  - Not ready and Not today take a child off today's lesson.
//
//  A child comes off a plan only when Up next wrote that plan this morning.
//  A plan Danny made himself is never changed: the mark is kept and the
//  plan stays where it is. A plan Up next made that is left with nobody goes
//  back to the Inbox (unscheduled, not discarded), where tomorrow's write
//  picks it up again.
//

import CoreData
import Foundation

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
        case noPlan, nobodyHadIt, saveFailed

        var errorDescription: String? {
            switch self {
            case .noPlan: "This lesson isn't on the calendar yet. Try again in a moment."
            case .nobodyHadIt: "Choose at least one child who had the lesson, or use Not ready."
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

    /// Records the lesson for everyone not marked Not ready and applies their
    /// choices; the Not ready children come off it and are first in line for
    /// it on the next school day.
    func record(
        _ card: Card, choices: [String: UpNextRecordChoice], note: String,
        context: NSManagedObjectContext, saveCoordinator: SaveCoordinator
    ) throws {
        guard let today, let assignment = plan(for: card, in: context), let lesson = assignment.lesson else {
            throw ActionError.noPlan
        }
        let ownPlan = isOwnPlan(assignment)
        let notReady = Set(card.children.map(\.id).filter { choices[$0] == .notReady })
        let present = Set(card.children.map(\.id).filter { !notReady.contains($0) }.compactMap(UUID.init(uuidString:)))
        guard !present.isEmpty else { throw ActionError.nobodyHadIt }

        let recorded = try PresentationRecorder.record(
            assignment, presentIDs: present, on: today, context: context, saveCoordinator: saveCoordinator
        )
        var decisions: [UUID: CaptureFollowUp] = [:]
        for id in present {
            decisions[id] = choices[id.uuidString]?.decision ?? .readyForNextLesson
        }
        let worked = Set(decisions.filter { $0.value.createsWork }.map(\.key))
        var input = PresentationSessionCommit.Input(
            assignment: assignment, lesson: lesson, studentIDs: Array(present), groupNote: note,
            childNotes: [:], decisions: decisions, allDecisions: decisions, checkIn: .nextWorkCycle,
            lessons: DataQueryService(context: context).fetchAllLessons()
        )
        input.alsoReady = worked
        _ = try PresentationSessionCommit.apply(input, context: context, saveCoordinator: saveCoordinator)

        for child in notReady { ledger.markNotReady(childID: child, lessonID: card.pick.lessonID, on: today) }
        for child in card.children.map(\.id) {
            UpNextYearPlanFollow.follow(
                childID: child, lessonID: card.pick.lessonID, on: today,
                notReady: notReady.contains(child), in: context
            )
        }
        _ = context.safeSave()
        if ownPlan, !recorded.keptOnPlan.isEmpty {
            returnToInbox(lessonID: card.pick.lessonID, children: Set(recorded.keptOnPlan), on: today, in: context)
        }
        message = Self.recordedLine(card, present: present.count, notReady: notReady.count)
        refresh(context: context)
    }

    private static func recordedLine(_ card: Card, present: Int, notReady: Int) -> String {
        var line = "\(card.lessonName) recorded for \(UpNextWords.count(present, "child", "children"))."
        if notReady > 0 {
            line += " \(UpNextWords.count(notReady, "child", "children")) not ready: first in line for it next time."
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

    /// The plan the recorder kept for the children who weren't there goes
    /// back to the Inbox, so it doesn't wait on today as "not recorded".
    private func returnToInbox(
        lessonID: String, children: Set<UUID>, on day: Date, in context: NSManagedObjectContext
    ) {
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(format: "lessonID == %@", lessonID)
        let kept = context.safeFetch(request).first { plan in
            !plan.isPresented && Set(plan.resolvedStudentIDs) == children
                && plan.scheduledFor.map { calendar.isDate($0, inSameDayAs: day) } == true
        }
        guard let kept else { return }
        kept.unschedule()
        if let id = kept.id?.uuidString { ledger.setReturned(true, planID: id) }
        _ = context.safeSave()
    }
}
