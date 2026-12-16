//
//  UpNextTodayModel+Actions.swift
//  Cosmic Daybook
//
//  Given, Not ready and Not today on Today's lesson rows.
//
//  - Given opens the one Given sheet (`GivenSheet`) on any planned lesson, in
//    the line or not (an adolescent lesson too; Danny, 2026-12-02). Its Done
//    records it through `LessonRecorder` (plan "Lessons essentials"): each
//    child Had it, Practising, Follow-up, Not ready or Absent (pre-filled from that
//    day's attendance), Mastered, earlier practice answered, the next lesson
//    in the strand queued undated, one save. Only children in the line's
//    pick get ledger marks and `UpNextYearPlanFollow`.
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

/// One lesson the Given sheet records: any planned lesson on Today or in the
/// sweep, with its Up next card when it has one.
struct UpNextGiven: Identifiable, Hashable {
    var id: String { planObjectID.uriRepresentation().absoluteString }
    let planObjectID: NSManagedObjectID
    let lessonID: String
    let lessonName: String
    /// "Geometry · Morning", or nil for a lesson outside the line.
    let header: String?
    var children: [UpNextRecordChild]
    /// The pick it stands for, when Up next picked it today.
    let card: UpNextTodayModel.Card?
    /// "Math · Lines · 3 of 7", when the line knows the strand.
    var strandLine: String?
    /// The next lesson in the strand, by name.
    var nextInStrand: String?
    /// The day it is recorded on unless the Day chip says otherwise.
    var day: Date
    /// The other day the Day chip offers (the plan's day, when that isn't
    /// `day`), or nil for no choice.
    var otherDay: Date?
}

/// One child on the Given sheet.
struct UpNextRecordChild: Identifiable, Hashable {
    /// Her student id, as a string.
    let id: String
    let name: String
    let checkFirst: String?
    /// Marked absent that day: Absent is pre-filled.
    let isAbsent: Bool
    /// Marked absent on the Day chip's other day, so switching days
    /// pre-fills that day's Absent instead.
    var isAbsentOnOtherDay = false
    /// Her open practice on earlier lessons of the strand.
    var earlierPractice: [UpNextEarlierPractice] = []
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

    /// The Given sheet's lesson for a planned lesson. Absent is read for the
    /// day it would be recorded on: `day` when the caller sets one (the
    /// sweep: the plan's own day), else `now`'s. Done reads it again.
    func given(
        for assignment: CDLessonAssignment, name: (UUID) -> String, checkFirst: [UUID: String] = [:],
        earlierPractice: [UUID: [UpNextEarlierPractice]] = [:],
        on day: Date? = nil, now: Date = Date(), context: NSManagedObjectContext
    ) -> UpNextGiven {
        let card = card(for: assignment)
        let planned = assignment.resolvedStudentIDs
        let recordDay = day.map(calendar.startOfDay) ?? recordDay(card: card, now: now)
        let absent = PresentationRecorder.absentStudentIDs(on: recordDay, among: Set(planned), context: context)
        // A child skipped that day ("Not today") starts as not there, like an
        // absent one: on Danny's own plan she stays on it (bug hunt 2026-12-15).
        let skipped = Set(ledger.withRecords(in: context).notToday(on: recordDay).map { $0.uppercased() })
        let planDay = assignment.scheduledFor.map(calendar.startOfDay)
        let otherDay = planDay.flatMap { calendar.isDate($0, inSameDayAs: recordDay) ? nil : $0 }
        let absentOtherDay = otherDay.map {
            PresentationRecorder.absentStudentIDs(on: $0, among: Set(planned), context: context)
        } ?? []
        let cardChecks = Dictionary(
            (card?.children ?? []).map { ($0.id.uppercased(), $0.checkFirst) }, uniquingKeysWith: { first, _ in first }
        )
        let children = planned.map { id in
            UpNextRecordChild(
                id: id.uuidString, name: name(id),
                checkFirst: checkFirst[id] ?? cardChecks[id.uuidString] ?? nil,
                isAbsent: absent.contains(id) || skipped.contains(id.uuidString.uppercased()),
                isAbsentOnOtherDay: absentOtherDay.contains(id),
                earlierPractice: earlierPractice[id] ?? []
            )
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let header = card.map { "\($0.pick.subject.title) · \($0.pick.half.title)" }
        let lessonID = card?.pick.lessonID ?? assignment.lessonID
        let strandLine = [subject(lessonID: lessonID)?.title, strandPosition(lessonID: lessonID)]
            .compactMap { $0 }.joined(separator: " · ")
        return UpNextGiven(
            planObjectID: assignment.objectID, lessonID: assignment.lessonID,
            lessonName: card?.lessonName ?? lessonNames[assignment.lessonID]
                ?? assignment.lesson?.name ?? "This lesson",
            header: header, children: children, card: card,
            strandLine: strandLine.isEmpty ? nil : strandLine,
            nextInStrand: nextInStrandName(after: lessonID),
            day: recordDay,
            otherDay: otherDay
        )
    }

    /// The day a lesson is recorded on: the line's today for a pick, else
    /// `now`'s day (as "Mark Presented Now" does).
    private func recordDay(card: Card?, now: Date) -> Date {
        if card != nil, let today { return today }
        return calendar.startOfDay(for: now)
    }

    /// Records the lesson through `LessonRecorder` with each child's answer.
    /// Not ready children aren't recorded: on Up next's own plan they come off
    /// it and are first in line for it next time; on any other plan they stay,
    /// undated, on a plan of their own. Absent children aren't recorded or
    /// marked: they stay planned. Returns the line to show.
    @discardableResult
    func record(
        _ given: UpNextGiven, _ recording: UpNextRecording, now: Date = Date(),
        context: NSManagedObjectContext, saveCoordinator: SaveCoordinator
    ) throws -> String {
        guard let assignment = (try? context.existingObject(with: given.planObjectID)) as? CDLessonAssignment,
              !assignment.isDeleted, assignment.lesson != nil else {
            throw ActionError.noPlan
        }
        let day = calendar.startOfDay(for: recording.day ?? given.day)
        let planned = assignment.resolvedStudentIDs + recording.flow.joined.filter {
            !assignment.resolvedStudentIDs.contains($0)
        }
        var choices = Self.choices(recording, planned: planned)
        choices.skipping = ledger.notALessons
        choices.flow.ledger = ledger
        let outcomes = LessonRecorder.outcomes(for: planned, choices: choices, on: day, context: context)
        let notReady = Set(planned.filter { outcomes[$0] == .notReady })
        let absent = Set(planned.filter { outcomes[$0] == .absent })
        guard planned.contains(where: { outcomes[$0]?.isRecorded == true }) else {
            throw absent.count == planned.count && !planned.isEmpty ? ActionError.everyoneAbsent : .nobodyHadIt
        }
        let ownPlan = given.card != nil && isOwnPlan(assignment)

        let receipt: LessonRecorder.Receipt
        do {
            receipt = try LessonRecorder.give(
                assignment, on: day, choices: choices, context: context, saveCoordinator: saveCoordinator,
                now: now
            ) {
                // Off Up next's own plan first, so no plan is left behind for
                // them: they are first in line for it next time instead.
                if ownPlan, !notReady.isEmpty {
                    self.remove(Set(notReady.map(\.uuidString)), from: assignment, in: context)
                }
            }.receipt
        } catch LessonRecorder.RecordError.saveFailed {
            throw ActionError.saveFailed
        }

        if let card = given.card {
            markLine(card, notReady: notReady, absent: absent, on: day, context: context)
        }
        let names = Dictionary(
            given.children.map { ($0.id.uppercased(), $0.name) }, uniquingKeysWith: { first, _ in first }
        )
        let line = Self.recordedLine(
            given.lessonName, present: receipt.recorded.count, notReady: notReady.count,
            absent: absent.compactMap { names[$0.uuidString] }.sorted(), inLine: ownPlan
        )
        if isActive { refresh(context: context) }
        return line
    }

    /// The sheet's answers, keyed by child id, for the planned children only.
    private static func choices(_ recording: UpNextRecording, planned: [UUID]) -> LessonRecorder.Choices {
        var choices = LessonRecorder.Choices(earlierPractice: recording.earlierPractice, note: recording.note)
        choices.followUpTitle = recording.followUpTitle
        choices.flow = recording.flow
        for id in planned {
            if let outcome = recording.outcomes[id.uuidString] { choices.outcomes[id] = outcome }
            if recording.mastered.contains(id.uuidString) { choices.mastered.insert(id) }
            if recording.alsoFollowUp.contains(id.uuidString) { choices.alsoFollowUp.insert(id) }
            if recording.childChose.contains(id.uuidString) { choices.childChose.insert(id) }
        }
        return choices
    }

    /// Up next's own marks after a Given, for the children in the pick only:
    /// Not ready is remembered, and each child there follows on her year plan.
    private func markLine(
        _ card: Card, notReady: Set<UUID>, absent: Set<UUID>, on day: Date, context: NSManagedObjectContext
    ) {
        let notReadyIDs = Set(notReady.map(\.uuidString))
        let absentIDs = Set(absent.map(\.uuidString))
        let ledger = ledger.withRecords(in: context)
        for child in card.pick.children {
            let id = child.uppercased()
            if notReadyIDs.contains(id) {
                ledger.markNotReady(childID: id, lessonID: card.pick.lessonID, on: day)
            }
            guard !absentIDs.contains(id) else { continue }
            UpNextYearPlanFollow.follow(
                childID: child, lessonID: card.pick.lessonID, on: day,
                notReady: notReadyIDs.contains(id), in: context
            )
        }
        if context.hasChanges { _ = context.safeSave() }
    }

    static func recordedLine(
        _ lessonName: String, present: Int, notReady: Int, absent: [String], inLine: Bool
    ) -> String {
        var line = "\(lessonName) recorded for \(UpNextWords.count(present, "child", "children"))."
        if notReady > 0 {
            line += inLine
                ? " \(UpNextWords.count(notReady, "child", "children")) not ready: first in line for it next time."
                : " \(UpNextWords.count(notReady, "child", "children")) not ready: still planned for it, with no date."
        }
        if !absent.isEmpty {
            let verb = absent.count == 1 ? "was away and stays" : "were away and stay"
            line += " \(PresentationSessionSummary.list(absent)) \(verb) planned."
        }
        return line
    }

    // MARK: - Not ready, Not today

    /// Takes children off today's lesson before it is given. Not today only
    /// skips them today. Not ready keeps a dated mark, and on her first two
    /// not-ready days the whole group waits with her: the lesson moves to the
    /// next school day for everyone. After that the others go ahead without
    /// her. `refreshes` false leaves the line as it was for a caller that
    /// reads the child's next lesson itself (the student page), so the line
    /// isn't run twice.
    func takeOff(
        _ children: Set<String>, from card: Card, notReady: Bool, struggling: Bool = false,
        context: NSManagedObjectContext, refreshes: Bool = true
    ) throws {
        guard let today, !children.isEmpty else { return }
        let ledger = ledger.withRecords(in: context)
        let lessonID = card.pick.lessonID
        for child in children {
            if notReady {
                ledger.markNotReady(childID: child, lessonID: lessonID, on: today)
                if struggling {
                    ledger.setPresentAgain(true, childID: child, lessonID: lessonID, on: today, struggling: true)
                }
                UpNextYearPlanFollow.follow(
                    childID: child, lessonID: lessonID, on: today, notReady: true, in: context
                )
            } else {
                ledger.setNotToday(true, childID: child, on: today)
            }
        }
        let waitsDays = loaded?.input.settings.groupWaitsDays ?? UpNextSettingsStore.current.groupWaitsDays
        let groupWaits = notReady && children.contains { child in
            Set(ledger.notReady(for: child)[lessonID] ?? []).count <= waitsDays
        }
        let assignment = plan(for: card, in: context)
        var planStays = false
        var movedTo: Date?
        if groupWaits {
            if let assignment {
                let next = nextSchoolDay(after: today, context: context)
                assignment.schedule(onDay: next, keepingTimeUsing: AppCalendar.shared)
                movedTo = next
            }
        } else if let assignment {
            if isOwnPlan(assignment) {
                remove(children, from: assignment, in: context)
            } else {
                planStays = true
            }
        }
        guard !context.hasChanges || context.safeSave() else { throw ActionError.saveFailed }
        message = Self.takeOffLine(
            who: PresentationSessionSummary.list(children.compactMap { names[$0] }.sorted()),
            count: children.count, lesson: card.lessonName, notReady: notReady, groupWaits: groupWaits,
            everyone: card.pick.children.count, movedTo: movedTo.map { UpNextWords.weekday($0) },
            planStays: planStays
        )
        if refreshes { refresh(context: context) }
    }

    /// What Not ready or Not today did, in a line.
    nonisolated static func takeOffLine(
        who: String, count: Int, lesson: String, notReady: Bool, groupWaits: Bool, everyone: Int,
        movedTo: String?, planStays: Bool
    ) -> String {
        let plural = count > 1
        guard notReady else {
            return "\(who) \(plural ? "skip" : "skips") \(lesson) today."
                + (planStays ? " Your plan stays on the calendar." : "")
        }
        let start = "\(who) \(plural ? "aren't" : "isn't") ready for \(lesson)."
        if groupWaits {
            let wait = everyone > count
                ? " The group waits a day with \(plural ? "them" : "her")" : " It waits a day"
            return start + wait + (movedTo.map { ": moved to \($0)." } ?? ".")
        }
        return start + (everyone > count ? " The others go ahead without \(plural ? "them" : "her")." : "")
            + (planStays ? " Your plan stays on the calendar." : "")
    }

    /// The next school day after `day`: the line's own when it has one.
    private func nextSchoolDay(after day: Date, context: NSManagedObjectContext) -> Date {
        loaded?.input.upcomingSchoolDays.first
            ?? SchoolCalendarService.shared.nextSchoolDaySync(after: day, using: context)
    }

    /// Undoes a Not today mark.
    func backToday(_ child: String, context: NSManagedObjectContext) {
        guard let today else { return }
        ledger.setNotToday(false, childID: child, on: today)
        // Not today took her off the plan Up next wrote for her today (or
        // sent hers back to the Inbox): she goes back on it. With none to go
        // back to, today is planned again for her (bug hunt 2026-12-15).
        if !restoreToWrittenPlan(child, on: today, context: context) { requestTopUp() }
        if context.hasChanges { _ = context.safeSave() }
        refresh(context: context)
    }

    /// Puts her back on the open plan this morning's write made for her
    /// group; one sent back to the Inbox comes back onto today. False when
    /// there is none.
    private func restoreToWrittenPlan(_ child: String, on today: Date, context: NSManagedObjectContext) -> Bool {
        let marks = ledger.withRecords(in: context)
        let key = child.uppercased()
        var restored = false
        for (planID, group) in marks.writtenGroups(on: today) where group.contains(key) {
            guard let uuid = UUID(uuidString: planID) else { continue }
            let request = CDFetchRequest(CDLessonAssignment.self)
            request.predicate = NSPredicate(format: "id == %@", uuid as CVarArg)
            guard let plan = context.safeFetch(request).first(where: { !$0.isDeleted && !$0.isPresented && !$0.isGiven })
            else { continue }
            if let when = plan.scheduledFor {
                guard calendar.isDate(when, inSameDayAs: today) else { continue }
            } else {
                guard marks.returnedPlans.contains(planID) || marks.returnedPlans.contains(planID.lowercased())
                else { continue }
                plan.schedule(onDay: today, keepingTimeUsing: calendar)
                marks.setReturned(false, planID: planID)
            }
            if !plan.studentIDs.contains(where: { $0.uppercased() == key }) {
                plan.studentIDs.append(child)
                plan.updateDenormalizedKeys()
                plan.modifiedAt = Date()
            }
            restored = true
        }
        return restored
    }

    // MARK: - Plans

    /// Takes children off a plan Up next made; one left with nobody goes back
    /// to the Inbox.
    func remove(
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

extension UpNextTodayModel {

    /// "Check Naomi is ready for Long Division." for the lesson about to
    /// start: its card's, or the line's pick for the same plan or lesson.
    func readyChecks(for given: UpNextGiven) -> [String] {
        if let card = given.card { return card.pick.readyChecks }
        guard let result else { return [] }
        let picks = result.today.picks + result.preview.flatMap(\.picks)
        let planIDs = Set((loaded?.plansByID ?? [:]).filter { $0.value == given.planObjectID }.keys.map { $0.uppercased() })
        return picks.first { $0.planID.map { planIDs.contains($0.uppercased()) } ?? false }?.readyChecks
            ?? picks.first { $0.lessonID.uppercased() == given.lessonID.uppercased() }?.readyChecks
            ?? []
    }
}

extension UpNextTodayModel {

    /// Notes Danny's own changes to the groups the morning write made: a
    /// child added, or one taken off who wasn't absent, not ready or not today.
    func noteSwaps(loaded: UpNextLoader.Loaded, ledger: UpNextLedger, context: NSManagedObjectContext) {
        let input = loaded.input
        let today = input.today
        let plans = Dictionary(
            input.plans.filter { $0.day == today }.map { ($0.id.uppercased(), Set($0.children)) },
            uniquingKeysWith: { first, _ in first }
        )
        let notReadyToday = Set(input.notReady.filter { $0.value.values.contains { $0.contains(today) } }.keys)
        let ignoring = (input.absent[today] ?? []).union(input.notToday).union(notReadyToday)
        guard !ledger.recordSwaps(now: plans, ignoring: ignoring, on: today).isEmpty, context.hasChanges else { return }
        _ = context.safeSave()
    }
}
