// StudentDetailViewModel.swift
// View model for StudentDetailView. Manages caches, selections, and derived summaries.
// Behavior-preserving cleanup: comments and MARKs only.

import Foundation
import SwiftUI
import CoreData

/// View model backing StudentDetailView.
/// Builds in-memory caches and exposes selection state for sheets.
/// All methods maintain existing behavior; this refactor adds structure and docs only.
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
            updateData(lessons: [], lessonAssignments: [])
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

        let neededLessonIDs = Set(open.map(\.resolvedLessonID))
        let fetchedLessons: [CDLesson]
        if !neededLessonIDs.isEmpty {
            // Just her lessons, by id. A capped whole-library read (the first
            // 1,000 rows in store order) silently left out lessons past it.
            let descriptor = CDFetchRequest(CDLesson.self)
            descriptor.predicate = NSPredicate(format: "id IN %@", Array(neededLessonIDs))
            fetchedLessons = viewContext.safeFetch(descriptor)
        } else {
            fetchedLessons = []
        }

        updateData(lessons: fetchedLessons, lessonAssignments: open)
    }

    // MARK: - Public API
    func updateData(lessons: [CDLesson], lessonAssignments: [CDLessonAssignment]) {
        // DEDUPLICATION: CloudKit sync can create duplicate records with the same ID.
        lessonsByID = Dictionary(
            lessons.uniqueByID.compactMap { l in l.id.map { ($0, l) } },
            uniquingKeysWith: { first, _ in first }
        )

        // Next lessons for this student (not yet presented)
        let studentID = student.id ?? UUID()
        let upcoming = lessonAssignments.filter { $0.resolvedStudentIDs.contains(studentID) && !$0.isPresented }
        let sorted = upcoming.sorted { lhs, rhs in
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
        // reads each work's notes from the row cache instead of faulting per row (N+1).
        descriptor.relationshipKeyPathsForPrefetching = ["unifiedNotes", "participants"]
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
        var lessons = lessonsByID.filter { ids.contains($0.key) }
        guard !missing.isEmpty else { return lessons }
        let descriptor = CDFetchRequest(CDLesson.self)
        descriptor.predicate = NSPredicate(format: "id IN %@", Array(missing))
        for lesson in viewContext.safeFetch(descriptor) {
            if let id = lesson.id, lessons[id] == nil { lessons[id] = lesson }
        }
        return lessons
    }

}
