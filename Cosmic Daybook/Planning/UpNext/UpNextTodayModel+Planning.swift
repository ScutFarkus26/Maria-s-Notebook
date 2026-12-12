//
//  UpNextTodayModel+Planning.swift
//  Cosmic Daybook
//
//  What the strip and its sheets need: the next lesson in a strand, the
//  strands to pick from, the unrecorded plans and their answers, and Plan a
//  lesson (a target) with its "what changes" preview.
//

import CoreData
import Foundation

extension UpNextTodayModel {

    // MARK: - Strands

    /// The lesson after `lessonID` in its strand, as "Next in Lines: Intersecting Lines".
    func nextInStrandLine(after lessonID: String) -> String? {
        guard let input = loaded?.input, let lesson = input.lessons[lessonID],
              let ids = input.strandLessons[lesson.strand], let index = ids.firstIndex(of: lessonID),
              index + 1 < ids.count, let next = input.lessons[ids[index + 1]] else { return nil }
        return "Next in \(lesson.strand.sequence): \(next.name) joins her line now."
    }

    /// The name of the lesson after `lessonID` in its strand, for the Given
    /// sheet's "Next: …" line; nil at the end of a strand or before Up next loads.
    func nextInStrandName(after lessonID: String) -> String? {
        guard let input = loaded?.input, let lesson = input.lessons[lessonID],
              let ids = input.strandLessons[lesson.strand], let index = ids.firstIndex(of: lessonID),
              index + 1 < ids.count else { return nil }
        return input.lessons[ids[index + 1]]?.name
    }

    /// The strands Pick a strand offers her in a subject: not the ones she
    /// has finished, and the ones needing a prerequisite last (`UpNextStrandOptions`).
    func strandOptions(child: String, subject: UpNextSubject) -> [UpNextStrandOption] {
        loaded?.input.strandOptions(child: child, subject: subject) ?? []
    }

    /// A child's current strands in a subject (one to three).
    func currentStrands(child: String, subject: UpNextSubject) -> [UpNextStrand] {
        loaded?.input.currentStrands[child]?[subject] ?? []
    }

    /// Saves Danny's pick for each child (an empty pick means no strand).
    func pickStrands(
        _ strands: [UpNextStrand], subject: UpNextSubject, for children: [String], context: NSManagedObjectContext
    ) {
        let ledger = ledger.withRecords(in: context)
        let kept = Array(strands.prefix(StrandPickStore.maxPerSubject))
        for child in children { ledger.setStrands(kept, subject: subject, for: child) }
        if context.hasChanges { _ = context.safeSave() }
        requestTopUp()
        let who = children.count == 1 ? (names[children[0]] ?? "She") : "\(children.count) children"
        let one = children.count == 1
        let picked = strands.map(\.sequence).joined(separator: " and ")
        message = strands.isEmpty
            ? "\(who) now \(one ? "has" : "have") no \(subject.title) strand."
            : "\(who) now \(one ? "follows" : "follow") \(picked)."
        refresh(context: context)
    }

    /// Children with no strand in a subject.
    func childrenWithoutStrand(_ subject: UpNextSubject) -> [String] {
        result?.noStrand[subject] ?? []
    }

    /// Plans today again for the children an answer just freed (see
    /// `UpNextLedger.requestTopUp`).
    private func requestTopUp() {
        guard let today = loaded?.input.today, ledger.written(on: today) != nil else { return }
        ledger.requestTopUp(on: today)
    }

    // MARK: - Modes and Mark ready

    /// How the subject is planned.
    func mode(_ subject: UpNextSubject) -> UpNextMode {
        loaded?.input.settings.mode(subject) ?? UpNextSettingsStore.current.mode(subject)
    }

    /// The lessons Mark ready offers in a subject, by strand then place
    /// (History with Geography).
    func readyCandidates(_ subject: UpNextSubject) -> [UpNextLesson] {
        plannableLessons.filter { lesson in
            (lesson.subject ?? (UpNextSubject.isHistory(lesson.strand.area) ? .geography : nil)) == subject
        }
    }

    /// The lessons marked ready for her in a subject, by name.
    func readyLessonNames(child: String, subject: UpNextSubject) -> [String] {
        guard let input = loaded?.input else { return [] }
        return (input.ready[child] ?? []).compactMap { id -> String? in
            guard let lesson = input.lessons[id],
                  (lesson.subject ?? (UpNextSubject.isHistory(lesson.strand.area) ? .geography : nil)) == subject
            else { return nil }
            return lesson.name
        }.sorted()
    }

    /// Marks a lesson ready for the children (an Inbox plan, `UpNextReadyWriter`).
    func markReady(lessonID: String, children: [String], context: NSManagedObjectContext) throws {
        guard let lessonUUID = UUID(uuidString: lessonID) else { throw UpNextTargetWriter.TargetError.noLesson }
        let marked = try UpNextReadyWriter.markReady(
            lessonID: lessonUUID, children: children.compactMap(UUID.init(uuidString:)), context: context
        )
        let name = lessonNames[lessonID] ?? "The lesson"
        let already = Set(marked.already.map(\.uuidString))
        let fresh = children.filter { !already.contains($0) }.compactMap { names[$0] }.sorted()
        message = fresh.isEmpty
            ? "\(name) was already ready or planned for them."
            : "\(name) is ready for \(PresentationSessionSummary.list(fresh))."
        refresh(context: context)
    }

    // MARK: - Plan a lesson

    /// The lessons Plan a lesson offers, by strand then place.
    var plannableLessons: [UpNextLesson] {
        guard let input = loaded?.input else { return [] }
        return input.strandLessons.keys.sorted { ($0.area, $0.sequence) < ($1.area, $1.sequence) }
            .flatMap { strand in (input.strandLessons[strand] ?? []).compactMap { input.lessons[$0] } }
    }

    var lineChildren: [UpNextChild] { loaded?.input.children ?? [] }

    /// Today and the school days the preview covers.
    var aimForDays: [Date] {
        guard let input = loaded?.input else { return [] }
        return [input.today] + input.upcomingSchoolDays
    }

    /// Plain lines for what a target would change, from the engine run with it.
    func whatChanges(lessonID: String, children: [String], day: Date, countsAs: UpNextSubject?) -> [String] {
        guard var input = loaded?.input, let before = result, !children.isEmpty else { return [] }
        let name = lessonNames[lessonID] ?? "This lesson"
        input.plans.append(UpNextPlan(
            id: "preview", lessonID: lessonID, day: day, children: children.sorted(), countsAs: countsAs
        ))
        let after = UpNextEngine.plan(input)
        var lines = ["\(UpNextWords.weekday(day)): \(name) goes first."]
        let beforeDays = [before.today] + before.preview
        let afterDays = [after.today] + after.preview
        guard let was = beforeDays.first(where: { $0.day == day }),
              let now = afterDays.first(where: { $0.day == day }) else { return lines }
        for child in children.sorted(by: { (names[$0] ?? "") < (names[$1] ?? "") }) {
            let childName = names[child] ?? "A child"
            let old = was.picks.first { $0.children.contains(child) && $0.lessonID != lessonID }
            if let old, !now.picks.contains(where: { $0.children.contains(child) && $0.lessonID == old.lessonID }) {
                lines.append("\(childName)'s \(lessonNames[old.lessonID] ?? "other lesson") moves to a later day.")
            }
        }
        let freed = children.filter { child in !was.picks.contains { $0.children.contains(child) } }
        if !freed.isEmpty {
            let list = PresentationSessionSummary.list(freed.compactMap { names[$0] }.sorted())
            lines.append("\(list) had nothing else planned \(UpNextWords.weekday(day)).")
        }
        let subject = countsAs ?? input.lessons[lessonID]?.subject ?? .geography
        lines.append("Their \(subject.title) for this week is covered.")
        return lines
    }

    /// The question to ask before planning the lesson, when it would give a
    /// child two of Danny's own plans in one half of the day.
    func halfDayQuestion(lessonID: String, children: [String], day: Date) -> String? {
        guard let input = loaded?.input else { return nil }
        let thatDay = input.plans.filter { $0.day == day && $0.isTarget && $0.lessonID != lessonID }
            .map { (lessonName: lessonNames[$0.lessonID] ?? "another lesson", children: Set($0.children)) }
        return UpNextHalfDayCheck.question(
            planning: lessonNames[lessonID] ?? "This lesson", children: children, plansThatDay: thatDay, names: names
        )
    }

    /// Puts the lesson on `day` as Danny's own plan (a target).
    func addTarget(
        lessonID: String, children: [String], day: Date, countsAs: UpNextSubject?, context: NSManagedObjectContext
    ) throws {
        guard let lessonUUID = UUID(uuidString: lessonID) else { throw UpNextTargetWriter.TargetError.noLesson }
        try UpNextTargetWriter.add(
            lessonID: lessonUUID, children: children.compactMap(UUID.init(uuidString:)), day: day,
            countsAs: isHistory(lessonID) ? (countsAs ?? .geography) : nil,
            context: context, ledger: ledger, calendar: calendar
        )
        message = "\(lessonNames[lessonID] ?? "The lesson") is planned for \(UpNextWords.weekday(day))."
        refresh(context: context)
    }

    /// Whether a lesson is a History lesson (it counts as Geography or Biology).
    func isHistory(_ lessonID: String) -> Bool {
        loaded?.input.lessons[lessonID]?.strand.area.caseInsensitiveCompare(UpNextSubject.historyArea) == .orderedSame
    }

    // MARK: - Not ready twice

    /// Try again: her Not ready marks on the lesson are cleared, and she is
    /// back in line for it.
    func tryAgain(_ item: UpNextFlagItem, context: NSManagedObjectContext) {
        ledger.withRecords(in: context).clearNotReady(childID: item.flag.childID, lessonID: item.flag.lessonID)
        if context.hasChanges { _ = context.safeSave() }
        message = "\(names[item.flag.childID] ?? "She") is back in line for \(lessonNames[item.flag.lessonID] ?? "it")."
        refresh(context: context)
    }

    /// Give the lesson before it again: planned for her on the next school day.
    func representEarlier(_ item: UpNextFlagItem, context: NSManagedObjectContext) throws {
        guard let input = loaded?.input, let lesson = input.lessons[item.flag.lessonID],
              let ids = input.strandLessons[lesson.strand], let index = ids.firstIndex(of: lesson.id), index > 0,
              let earlier = UUID(uuidString: ids[index - 1]), let child = UUID(uuidString: item.flag.childID) else {
            message = "This is the first lesson in its strand, so there is no lesson before it."
            return
        }
        let day = input.upcomingSchoolDays.first ?? input.today
        try UpNextTargetWriter.add(
            lessonID: earlier, children: [child], day: day, countsAs: nil,
            context: context, ledger: ledger, calendar: calendar
        )
        ledger.withRecords(in: context).clearNotReady(childID: item.flag.childID, lessonID: item.flag.lessonID)
        if context.hasChanges { _ = context.safeSave() }
        message = "\(lessonNames[ids[index - 1]] ?? "The lesson before") is planned for "
            + "\(names[item.flag.childID] ?? "her") on \(UpNextWords.weekday(day))."
        refresh(context: context)
    }

    /// Rest the subject a week: no lesson in it for her for five school days.
    func restSubject(_ item: UpNextFlagItem, context: NSManagedObjectContext) {
        guard let input = loaded?.input, let subject = input.lessons[item.flag.lessonID]?.subject
            ?? (isHistory(item.flag.lessonID) ? .geography : nil) else { return }
        let last = YearPlanPacing.advance(from: input.today, bySchoolDays: 5, in: context)
        ledger.rest(childID: item.flag.childID, subject: subject, through: last)
        ledger.withRecords(in: context).clearNotReady(childID: item.flag.childID, lessonID: item.flag.lessonID)
        if context.hasChanges { _ = context.safeSave() }
        message = "\(names[item.flag.childID] ?? "She") rests \(subject.title) until \(UpNextWords.weekday(last))."
        refresh(context: context)
    }
}
