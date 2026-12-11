// StudentDetailViewModel.swift
// View model for StudentDetailView: her plans, her next lesson, her work,
// Not ready on the Up next card, and the Learning tab's loaded model, which
// lives here so switching tabs doesn't read it all again.

import Foundation
import SwiftUI
import CoreData

/// View model backing StudentDetailView.
@Observable
final class StudentDetailViewModel {
    // MARK: - Properties
    let student: CDStudent

    // MARK: - Caches
    private(set) var lessonsByID: [UUID: CDLesson] = [:]
    private(set) var nextLessonsForStudent: [LessonAssignmentSnapshot] = []
    /// Her next lesson by the one rule the roster's column reads
    /// (`StudentUpNext`): the Up next line's pick, else her earliest plan.
    private(set) var upNext: StudentUpNext.NextLesson?
    /// The Learning tab's loaded state, kept here so a tab switch shows what
    /// was read instead of reading it all again.
    let learning = StudentLearningModel()

    // MARK: - Initialization
    init(student: CDStudent) {
        self.student = student
    }

    // MARK: - Data Loading
    /// Loads her presentations not yet given and their lessons. Only hers
    /// leave the store (`StudentAssignmentsFetch`): this read every
    /// presentation in the notebook, given ones included, and kept hers.
    /// `readsUpNext` false (the Sample Class) leaves the Up next line out of
    /// her next lesson.
    func loadData(viewContext: NSManagedObjectContext, readsUpNext: Bool = true) {
        upNext = student.id.flatMap {
            StudentUpNext.nextLesson(for: $0, in: viewContext, readsUpNext: readsUpNext)
        }
        guard let studentID = student.id else {
            apply(lessons: [:], open: [])
            return
        }
        let open = StudentAssignmentsFetch.assignments(
            of: studentID,
            matching: NSPredicate(format: "stateRaw != %@", LessonAssignmentState.presented.rawValue),
            sortedBy: [
                NSSortDescriptor(keyPath: \CDLessonAssignment.scheduledFor, ascending: true),
                NSSortDescriptor(keyPath: \CDLessonAssignment.createdAt, ascending: true)
            ],
            in: viewContext
        )

        // Just her lessons, by id. A capped whole-library read (the first
        // 1,000 rows in store order) silently left out lessons past it.
        let lessons = DataQueryService(context: viewContext).fetchLessons(ids: Set(open.map(\.resolvedLessonID)))
        apply(lessons: lessons, open: open)
    }

    // MARK: - Public API

    /// Keeps her lessons and her plans not yet given, unscheduled ones last.
    /// The fetch already kept only hers and only those not given
    /// (`StudentAssignmentsFetch`, `stateRaw != presented`), so nothing is
    /// filtered again here; the sort stays, since the store puts plans with
    /// no day first.
    private func apply(lessons: [UUID: CDLesson], open: [CDLessonAssignment]) {
        lessonsByID = lessons
        let sorted = open.sorted { lhs, rhs in
            switch (lhs.scheduledFor, rhs.scheduledFor) {
            case let (l?, r?):
                return l < r
            case (nil, nil):
                return (lhs.createdAt ?? .distantPast) < (rhs.createdAt ?? .distantPast)
            case (nil, _?):
                return false
            case (_?, nil):
                return true
            }
        }
        nextLessonsForStudent = sorted.map { $0.snapshot() }
    }

    // MARK: - Business Logic (moved from View)

    /// Fetch work models for the student (non-complete only): the rows she
    /// owns, plus rows she is a passenger on when no copy in that group is
    /// hers — the same rule the MCP `student_work` reader applies, see
    /// `WorkOwnership.work`.
    func fetchWorkModelsForStudent(viewContext: NSManagedObjectContext) -> [CDWorkModel] {
        guard let studentID = student.id else { return [] }
        let sid = studentID.uuidString
        let predicate = NSPredicate(
            format: "(studentID == %@ OR ANY participants.studentID == %@) AND statusRaw IN %@",
            sid, sid, WorkStatus.openRawValues
        )
        let descriptor = CDFetchRequest(CDWorkModel.self)
        descriptor.predicate = predicate
        descriptor.sortDescriptors = [NSSortDescriptor(keyPath: \CDWorkModel.createdAt, ascending: false)]
        descriptor.fetchLimit = 500 // Reasonable limit for incomplete work per student
        // Prefetch unifiedNotes so StudentOverviewTab's needsAttention/latestNoteDate
        // reads each work's notes from the row cache instead of faulting per row (N+1),
        // and checkIns, which each Working on card reads as it draws.
        descriptor.relationshipKeyPathsForPrefetching = ["unifiedNotes", "participants", "checkIns"]
        return WorkOwnership.work(
            of: studentID, among: viewContext.safeFetch(descriptor), in: viewContext
        )
    }

    /// The lessons `work` comes from, by id, for the work cards' names:
    /// `lessonsByID` holds only her lessons not yet given, and most work
    /// follows a given one.
    func lessonsForWork(_ work: [CDWorkModel], viewContext: NSManagedObjectContext) -> [UUID: CDLesson] {
        let ids = Set(work.compactMap { UUID(uuidString: $0.lessonID) })
        let missing = ids.subtracting(lessonsByID.keys)
        let lessons = lessonsByID.filter { ids.contains($0.key) }
        guard !missing.isEmpty else { return lessons }
        return lessons.merging(DataQueryService(context: viewContext).fetchLessons(ids: missing)) { held, _ in held }
    }

    // MARK: - Not ready

    /// What Not ready on the Up next card came to.
    enum NotReadyOutcome: Equatable {
        /// Taken off today's pick; the line's sentence, when it has one.
        case done(message: String?)
        /// Today's line has no card with her on this lesson.
        case notFound
        case saveFailed
    }

    /// Takes her off today's pick for `lessonID` the way Today's Up next card
    /// does (`UpNextTodayModel.takeOff`), so she is first in line for it next
    /// time. The line is run once here, to find the card; it isn't run again
    /// after the change (`refreshes: false`), since the page's reload reads
    /// her next lesson. It used to run three times: to find the card, inside
    /// `takeOff`, and in the page's reload.
    func markNotReady(lessonID: UUID, viewContext: NSManagedObjectContext) -> NotReadyOutcome {
        guard let studentID = student.id else { return .notFound }
        let line = UpNextTodayModel()
        // The Sample Class's own line, as on its Today (picks on every device).
        if UpNextLedger.isSampleClass(viewContext) { line.useSampleClass() }
        line.refresh(context: viewContext)
        let card = line.cards.first { card in
            UUID(uuidString: card.pick.lessonID) == lessonID
                && card.children.contains { UUID(uuidString: $0.id) == studentID }
        }
        guard let card else { return .notFound }
        do {
            try line.takeOff(
                [studentID.uuidString], from: card, notReady: true, context: viewContext, refreshes: false
            )
            return .done(message: line.message)
        } catch {
            return .saveFailed
        }
    }

}
