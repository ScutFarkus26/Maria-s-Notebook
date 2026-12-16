// LessonRecorder+LessonFlow.swift
// The "How did it go?" sheet's newer answers (plan "Giving a lesson",
// step 4), written by `LessonRecorder.write` with the rest so one save and
// one Undo cover them:
//
//  - Got it or Shaky for each child who took part (Up next's records-only
//    mark, `UpNextLedger.setUnderstanding`).
//  - Her own "What to do" line on her practice and follow-up, and Needed
//    first on either (`CDWorkModel.isNeededFirst`).
//  - Follow-up together: the follow-up copies of the ticked children linked
//    as one piece of work (`WorkAssignmentService.link`).
//  - A note about one child (`QuickNote`, naming only her).
//  - Why not ready: More practice makes a practice item, Needed first, on
//    the lesson itself, so the ready check holds her until it's done; More
//    support adds a note and plans the lesson again two school days on;
//    Present again flags it to give her again (Up next's present-again mark).
//    A note about a child who wasn't ready goes on the plan that holds her.
//  - Someone joined: added to the plan before it is recorded, when enrolled.
//
// No schema change: every mark is a string an older build ignores.

import CoreData
import Foundation

/// What the "How did it go?" sheet adds to `LessonRecorder.Choices`.
struct LessonFlowChoices {
    var understanding: [UUID: LessonUnderstanding] = [:]
    /// Her own practice line; blank or missing uses the shared one.
    var practiceTitles: [UUID: String] = [:]
    /// Her own follow-up line; blank or missing uses the shared one.
    var followUpTitles: [UUID: String] = [:]
    var neededFirstPractice: Set<UUID> = []
    var neededFirstFollowUp: Set<UUID> = []
    /// A note about one child.
    var childNotes: [UUID: String] = [:]
    var notReadyWhy: [UUID: NotReadyReason] = [:]
    /// Children who joined the lesson though they weren't on the plan.
    var joined: [UUID] = []
    /// Children whose follow-up is one piece of work done together.
    var together: Set<UUID> = []
    /// The ledger Shaky, Why not ready and Present again go in; nil is the
    /// synced one (the Sample Class passes its own).
    var ledger: UpNextLedger?
}

extension LessonRecorder {

    /// Adds the children who joined to the plan, enrolled ones only, before
    /// it is recorded. Returns who was added.
    @discardableResult
    static func addJoined(
        _ joined: [UUID], to assignment: CDLessonAssignment, context: NSManagedObjectContext
    ) -> [UUID] {
        let have = Set(assignment.resolvedStudentIDs)
        let wanted = joined.filter { !have.contains($0) }
        guard !wanted.isEmpty else { return [] }
        let enrolled = DataQueryService(context: context).fetchStudents(ids: Set(wanted))
            .filter { $0.enrollmentStatus == .enrolled }
            .compactMap(\.id)
        let added = wanted.filter(Set(enrolled).contains)
        guard !added.isEmpty else { return [] }
        assignment.studentIDs += added.map(\.uuidString)
        assignment.modifiedAt = Date()
        return added
    }

    /// The flow's answers for the children who took part, after the record
    /// and its work are written. Saves nothing.
    static func applyFlow(
        _ flow: LessonFlowChoices, assignment: CDLessonAssignment, recorded: [UUID],
        on day: Date, context: NSManagedObjectContext
    ) {
        guard let lessonID = assignment.lesson?.id?.uuidString else { return }
        let ledger = (flow.ledger ?? .synced).withRecords(in: context)
        for id in recorded {
            if let understanding = flow.understanding[id] {
                ledger.setUnderstanding(understanding, childID: id.uuidString, lessonID: lessonID, on: day)
            }
        }
        shapeWork(flow, presentationID: assignment.id, recorded: Set(recorded), context: context)
        for (id, body) in flow.childNotes where recorded.contains(id) {
            let note = body.trimmed()
            guard !note.isEmpty else { continue }
            _ = QuickNote.insert(body: note, presentation: assignment, students: [id], context: context)
        }
    }

    /// Titles, Needed first and Together on the work this record just made.
    private static func shapeWork(
        _ flow: LessonFlowChoices, presentationID: UUID?, recorded: Set<UUID>, context: NSManagedObjectContext
    ) {
        guard let presentationID else { return }
        let request = CDFetchRequest(CDWorkModel.self)
        request.predicate = NSPredicate(format: "presentationID == %@", presentationID.uuidString)
        var together: [CDWorkModel] = []
        for work in context.safeFetch(request) where !work.isDeleted {
            guard let child = UUID(uuidString: work.studentID), recorded.contains(child) else { continue }
            let isFollowUp = work.kind == .followUpAssignment
            guard isFollowUp || work.kind == .practiceLesson else { continue }
            let title = (isFollowUp ? flow.followUpTitles : flow.practiceTitles)[child]?.trimmed() ?? ""
            if !title.isEmpty { work.title = title }
            if (isFollowUp ? flow.neededFirstFollowUp : flow.neededFirstPractice).contains(child) {
                work.isNeededFirst = true
            }
            if isFollowUp, flow.together.contains(child) { together.append(work) }
        }
        WorkAssignmentService.link(together, in: context)
    }

    // MARK: - Not ready

    /// What each Not ready reason does, and her note, for the children kept
    /// off the record (`notReady`). Each stays on the plan that holds her for
    /// the lesson (found by fetch, so a plan made in this write counts); one
    /// with More support moves to a plan of her own two school days on, made
    /// when nothing holds her (Up next takes her off its own plan). Saves nothing.
    ///
    /// When no plan holds her (she has had it before, say), her note goes on
    /// `given`, the presentation being recorded, naming only her.
    static func applyNotReady(
        _ flow: LessonFlowChoices, notReady: Set<UUID>, lesson: CDLesson, on day: Date,
        given: CDLessonAssignment? = nil, now: Date = Date(), context: NSManagedObjectContext
    ) {
        guard !notReady.isEmpty, let lessonID = lesson.id else { return }
        let ledger = (flow.ledger ?? .synced).withRecords(in: context)
        for id in notReady.sorted(by: { $0.uuidString < $1.uuidString }) {
            let reason = flow.notReadyWhy[id]
            let note = flow.childNotes[id]?.trimmed() ?? ""
            guard reason != nil || !note.isEmpty else { continue }
            var plan = PresentationNextLessonContext.unpresentedPlans(for: lessonID, in: context)
                .first { $0.resolvedStudentIDs.contains(id) }
            if let reason {
                ledger.setNotReadyWhy(reason, childID: id.uuidString, lessonID: lessonID.uuidString, on: day)
                switch reason {
                case .morePractice:
                    makeNeededFirstPractice(for: id, lesson: lesson, context: context)
                case .moreSupport:
                    plan = supportPlan(for: id, from: plan, lesson: lesson, on: day, now: now, context: context)
                case .presentAgain:
                    ledger.setPresentAgain(true, childID: id.uuidString, lessonID: lessonID.uuidString, on: day)
                }
            }
            let words = [reason == .moreSupport ? "\(lesson.name): needs more support first." : nil, note]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
            if let target = plan ?? given, !words.isEmpty {
                _ = QuickNote.insert(body: words, presentation: target, students: [id], context: context)
            }
        }
    }

    /// Her own plan for the lesson, two school days on: the one holding her
    /// alone, else split off the one she shares, else a new one.
    private static func supportPlan(
        for child: UUID, from plan: CDLessonAssignment?, lesson: CDLesson, on day: Date, now: Date,
        context: NSManagedObjectContext
    ) -> CDLessonAssignment {
        let own: CDLessonAssignment
        if let plan, plan.resolvedStudentIDs == [child] {
            own = plan
        } else if let plan {
            own = PresentationRecorder.keepOnPlan(
                [child], takenOffOf: plan, lesson: lesson,
                keeping: plan.resolvedStudentIDs.filter { $0 != child }, context: context
            )
        } else {
            own = PresentationFactory.makeDraft(
                lesson: lesson, students: DataQueryService(context: context).fetchStudents(ids: [child]),
                context: context
            )
        }
        // Counted from today when answered on a later day (from "Before you
        // go"), so the new plan never lands on a day already past.
        let from = max(AppCalendar.startOfDay(day), AppCalendar.startOfDay(now))
        own.schedule(onDay: supportDay(after: from, context: context), keepingTimeUsing: AppCalendar.shared)
        // Planned again: her earlier practice's check-in comes before it.
        PracticeCheckInTiming.followPlannedLessons([own], in: context)
        return own
    }

    /// The school day `NotReadyReason.supportWaitDays` school days after `day`.
    static func supportDay(after day: Date, context: NSManagedObjectContext) -> Date {
        var cursor = AppCalendar.startOfDay(day)
        for _ in 0..<NotReadyReason.supportWaitDays {
            cursor = SchoolDayChecker.schoolDay(from: cursor, forward: true, using: context) ?? cursor
        }
        return cursor
    }

    /// "Practice: <lesson>", Needed first, for a child not ready for it.
    private static func makeNeededFirstPractice(for child: UUID, lesson: CDLesson, context: NSManagedObjectContext) {
        guard let lessonID = lesson.id?.uuidString else { return }
        let request = CDFetchRequest(CDWorkModel.self)
        request.predicate = NSPredicate(
            format: "studentID == %@ AND lessonID == %@ AND kindRaw == %@",
            child.uuidString, lessonID, WorkKind.practiceLesson.rawValue
        )
        if let open = context.safeFetch(request).first(where: { !$0.isDeleted && $0.status.isOpen }) {
            open.isNeededFirst = true
            return
        }
        // Made the one way new work is, so its participant row, assignment
        // and presentation links are right. A child who has left gets none.
        guard let lessonUUID = lesson.id, let work = try? WorkRepository(context: context).createWork(
            studentID: child, lessonID: lessonUUID, kind: .practiceLesson, saveImmediately: false
        ) else { return }
        work.isNeededFirst = true
    }
}

// MARK: - Present again's key-value copy

extension LessonRecorder {

    /// Present again is written as a record and, for older builds and other
    /// devices, to key-value storage too (`UpNextLedger.presentAgainKey`).
    /// Taking back a Given undoes the record but not that copy, which would
    /// bring the flag back; this remembers what was there before the write
    /// so the entries it added can be taken out again.
    struct PresentAgainCopy {
        /// The ledger as it stores the key, without records (the Sample
        /// Class's own when it records).
        let ledger: UpNextLedger
        let before: [String]

        init(_ flow: LessonFlowChoices) {
            ledger = flow.ledger ?? .synced
            before = ledger.marksInRecords ? [] : ledger.read(UpNextLedger.presentAgainKey)
        }

        /// The entries in key-value storage now that weren't there before.
        func added() -> [String] {
            guard !ledger.marksInRecords else { return [] }
            let had = Set(before)
            return ledger.read(UpNextLedger.presentAgainKey).filter { !had.contains($0) }
        }

        /// Takes `entries` back out of key-value storage.
        func takeBack(_ entries: [String]) {
            ledger.removeStored(entries, key: UpNextLedger.presentAgainKey)
        }
    }
}
