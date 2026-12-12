// LessonRecorder+Outcomes.swift
// The after-the-record half of `LessonRecorder` (plan "Lessons essentials",
// step 1): each child's decision, the next lesson in the strand queued
// undated, and earlier practice answered. Saves nothing.

import CoreData
import Foundation

extension LessonRecorder {

    /// What `applyOutcomes` wrote.
    struct Applied: Equatable {
        var workCount = 0
        /// The undated plan the next lesson in the strand went on, when one was made.
        var nextLessonQueued = false
    }

    /// The outcomes on a lesson already on record, one decision per child.
    /// Practice is titled `practiceTitle` and follow-up work `followUpTitle`
    /// (blank gives the default title). See `applyOutcomes(entries:)`.
    @discardableResult
    static func applyOutcomes(
        _ assignment: CDLessonAssignment,
        lesson: CDLesson,
        decisions: [UUID: CaptureFollowUp],
        practiceTitle: String = "",
        followUpTitle: String = "",
        alsoFollowUp: Set<UUID> = [],
        childChose: Set<UUID> = [],
        lessons: [CDLesson]? = nil,
        skipping: Set<String>? = nil,
        context: NSManagedObjectContext,
        now: Date = Date()
    ) throws -> Applied {
        var entries = decisions.map { id, decision in
            CaptureFollowUpPersistence.Entry(
                studentID: id, observation: "", followUp: decision,
                followUpDetail: decision == .practice ? practiceTitle
                    : decision == .followUpWork ? followUpTitle : ""
            )
        }
        // Practice and Follow-up both: a second entry makes her follow-up work.
        for id in alsoFollowUp where decisions[id] == .practice {
            entries.append(CaptureFollowUpPersistence.Entry(
                studentID: id, observation: "", followUp: .followUpWork, followUpDetail: followUpTitle
            ))
        }
        let applied = try applyOutcomes(
            assignment, lesson: lesson, entries: entries, lessons: lessons, skipping: skipping,
            context: context, now: now
        )
        markChildChoice(childChose, presentationID: assignment.id, context: context)
        return applied
    }

    /// Marks the follow-up work of the children in `chose` "She chose"
    /// (`WorkSourceContextType.childChoice`); the rest stay as the guide set
    /// them. No schema change: an older build reads the raw value as none.
    static func markChildChoice(_ chose: Set<UUID>, presentationID: UUID?, context: NSManagedObjectContext) {
        guard !chose.isEmpty, let presentationID else { return }
        let request = CDFetchRequest(CDWorkModel.self)
        request.predicate = NSPredicate(
            format: "presentationID == %@ AND kindRaw == %@",
            presentationID.uuidString, WorkKind.followUpAssignment.rawValue
        )
        for work in context.safeFetch(request) where !work.isDeleted {
            guard let child = UUID(uuidString: work.studentID), chose.contains(child),
                  work.sourceContextType == nil else { continue }
            work.sourceContextType = .childChoice
        }
    }

    /// The outcomes on a lesson already on record, the one way every path
    /// writes them: each child's outcome on her row of the record
    /// (`CDLessonPresentation.outcome`, schema 27), her decision and
    /// follow-up row (`CaptureFollowUpPersistence`), work with no due date
    /// and no check-in (Claude's calls too, since step 8), and the next
    /// lesson in the strand queued undated for every child who is ready for
    /// it, Practising ones included. Claude and the command bar, which find
    /// the record their own way, call this directly. Saves nothing.
    @discardableResult
    static func applyOutcomes(
        _ assignment: CDLessonAssignment,
        lesson: CDLesson,
        entries: [CaptureFollowUpPersistence.Entry],
        lessons: [CDLesson]? = nil,
        skipping: Set<String>? = nil,
        context: NSManagedObjectContext,
        now: Date = Date()
    ) throws -> Applied {
        guard !entries.isEmpty, let presentationID = assignment.id, let lessonID = lesson.id else {
            return Applied()
        }
        let catalog = lessons ?? SharedRecordReads.lessons(in: context)
        stampOutcomes(entries, presentationID: presentationID, context: context)
        let persistence = CapturePersistenceContext(
            lessonID: lessonID, lessonName: lesson.name, presentationID: presentationID, context: context
        )
        // No new check-in day. Filed again, a follow-up row keeps the day it has.
        var kept: [UUID: Date] = [:]
        for row in PresentationFollowUpService.rows(for: presentationID, in: context) {
            guard let child = UUID(uuidString: row.studentID), let day = row.followUpReviewAt else { continue }
            kept[child] = AppCalendar.startOfDay(day)
        }
        var applied = Applied()
        for (day, group) in Dictionary(grouping: entries, by: { kept[$0.studentID] }) {
            applied.workCount += try CaptureFollowUpPersistence.persist(
                group, assignment: assignment, lesson: lesson, persistence: persistence, reviewAt: day, now: now
            )
        }
        // Practising is ready for the next lesson too, alongside the practice.
        let ready = Set(entries.filter {
            $0.followUp == .readyForNextLesson || $0.followUp.createsWork
        }.map(\.studentID))
        for id in ready { assignment.confirmStudent(id) }
        applied.nextLessonQueued = queueNextLesson(
            after: lesson, for: ready, lessons: catalog, skipping: skipping, context: context
        ) != nil
        return applied
    }

    /// Writes each child's outcome on her row of the record: Practising for
    /// practice, Follow-up for follow-up work, Had it for every other
    /// decision. A row already saying so is left alone; a child with no row
    /// (not ready, absent) gets none.
    static func stampOutcomes(
        _ entries: [CaptureFollowUpPersistence.Entry], presentationID: UUID, context: NSManagedObjectContext
    ) {
        var outcomes: [String: LessonOutcome] = [:]
        for entry in entries {
            // Practice and Follow-up both read as Practising.
            if entry.followUp == .followUpWork, outcomes[entry.studentID.uuidString] == .practising { continue }
            outcomes[entry.studentID.uuidString] = switch entry.followUp {
            case .practice: .practising
            case .followUpWork: .followUp
            default: .hadIt
            }
        }
        let request = CDFetchRequest(CDLessonPresentation.self)
        request.predicate = NSPredicate(format: "presentationID == %@", presentationID.uuidString)
        for row in context.safeFetch(request) where !row.isDeleted {
            let child = UUID(uuidString: row.studentID.trimmingCharacters(in: .whitespacesAndNewlines))?.uuidString
            guard let outcome = child.flatMap({ outcomes[$0] }), row.outcome != outcome.rawValue else { continue }
            row.outcome = outcome.rawValue
        }
    }

    /// The next lesson in `lesson`'s strand, on one undated plan (Next up)
    /// for the children in `ready` who haven't had it and aren't already
    /// planned for it. Never dated
    /// from the year plan; their year-plan entries for it point at the plan.
    /// The one next-lesson rule: `LessonOrder`'s order, stepping over what
    /// Up next marks "not a lesson", the same lesson the Given sheet's
    /// "Next:" line and Up next's strands name. Saves nothing.
    @discardableResult
    static func queueNextLesson(
        after lesson: CDLesson, for ready: Set<UUID>, lessons: [CDLesson]?, skipping: Set<String>? = nil,
        context: NSManagedObjectContext
    ) -> CDLessonAssignment? {
        guard !ready.isEmpty else { return nil }
        let catalog = lessons ?? SharedRecordReads.lessons(in: context)
        guard let next = PlanNextLessonService.findNextLesson(
            after: lesson, in: catalog, skipping: skipping ?? UpNextLedger.synced.notALessons
        ),
              let nextID = next.id else { return nil }
        let existing = PresentationNextLessonContext.unpresentedPlans(for: nextID, in: context)
        // Had it already (given on another day, or "previously presented"):
        // Up next's line skips it for her, so nothing is queued either.
        let had = Set(
            (PresentationRecordIndex(lessonIDs: [nextID.uuidString], in: context)
                .givenByLesson[nextID.uuidString] ?? [:]).keys.compactMap(UUID.init(uuidString:))
        )
        let toPlan = ready.subtracting(existing.flatMap(\.resolvedStudentIDs)).subtracting(had)
        guard !toPlan.isEmpty, case .success(let plan) = PlanNextLessonService.planLesson(
            next, forStudents: toPlan, allStudents: [], allLessons: catalog,
            existingLessonAssignments: existing, context: context, autoPromoteFromYearPlan: false
        ) else { return nil }
        YearPlanPromotionService.promoteMatchingEntries(into: plan, context: context)
        return plan
    }

    // MARK: - Earlier practice

    /// Today's "Look first" buttons: one answer to one piece of earlier
    /// practice, saved on its own. Nothing is left behind on a failed save.
    static func settle(
        _ answers: [NSManagedObjectID: PracticeAnswer], on day: Date = Date(),
        context: NSManagedObjectContext, saveCoordinator: SaveCoordinator
    ) throws {
        let transaction = ContextMutationTransaction(context: context)
        do {
            guard try answerEarlierPractice(answers, on: AppCalendar.startOfDay(day), context: context) > 0 else {
                transaction.commit()
                return
            }
            guard saveCoordinator.save(context, reason: "Answering earlier practice", alertOnFailure: false) else {
                throw RecordError.saveFailed
            }
            transaction.commit()
        } catch {
            transaction.rollback()
            throw error
        }
    }

    /// Still going is a "seen" log, Done closes the row as Finished, Set aside
    /// closes it as Incomplete, Mastered
    /// marks the child mastered on that row's lesson (which closes it as
    /// Mastered). Saves nothing. Returns how many rows were answered.
    static func answerEarlierPractice(
        _ answers: [NSManagedObjectID: PracticeAnswer], on day: Date, context: NSManagedObjectContext
    ) throws -> Int {
        var count = 0
        for (objectID, answer) in answers {
            guard let work = context.existing(CDWorkModel.self, objectID), !work.isDeleted, work.status.isOpen
            else { continue }
            switch answer {
            case .stillGoing:
                try WorkLogService.log([.init(work: work)], on: day, context: context, saveImmediately: false)
            case .done:
                try WorkLogService.log(
                    [.init(work: work, status: .done)], on: day, context: context, saveImmediately: false
                )
            case .setAside:
                // Put away unfinished: closed as Incomplete, so it no longer
                // asks to be checked before her next lesson.
                try WorkLogService.log(
                    [.init(work: work, status: .incomplete)], on: day, context: context, saveImmediately: false
                )
            case .mastered:
                guard let lessonID = UUID(uuidString: work.lessonID),
                      let studentID = UUID(uuidString: work.studentID) else { continue }
                let outcome = MasteryMarking.mark([studentID], lessonID: lessonID, on: day, in: context)
                if work.status.isOpen, outcome.unrecorded.contains(studentID) {
                    // No record of the lesson to mark: the practice still closes as Mastered.
                    try WorkLogService.log(
                        [.init(work: work, status: .mastered)], on: day, context: context, saveImmediately: false
                    )
                }
            }
            count += 1
        }
        return count
    }
}
