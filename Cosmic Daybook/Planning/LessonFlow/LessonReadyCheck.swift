// LessonReadyCheck.swift
// "Who's in it, and are they ready?" (plan "Giving a lesson", step 3): for
// each child on a lesson, the lesson before it in the strand (Got it, Shaky
// or didn't have it), her practice and follow-up on the strand (done or
// open, and whether it's Needed first), and an overall Ready / Almost / Not
// yet, with "2 of 4 ready" and a line saying why. Worked out here apart from
// the view (`LessonReadyCheckSection`) so the rules are tested.
//
// - Not yet: she didn't have the lesson before, or she has open work marked
//   Needed first (or a Needed first item past its due day).
// - Almost: Shaky on the lesson before, or open work that isn't Needed first.
// - Ready: none of that.
// - No warnings (everyone Ready) for a group of the other class in one of
//   its subjects while the Merged classes add-on is on, or a one-child
//   catch-up lesson (the allowed exceptions).

import CoreData
import Foundation

nonisolated enum LessonReadiness: Int, Comparable, Sendable {
    case notYet, almost, ready

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    var title: String {
        switch self {
        case .ready: "Ready"
        case .almost: "Almost"
        case .notYet: "Not yet"
        }
    }
}

/// One piece of practice or follow-up the check shows.
nonisolated struct ReadyCheckWork: Identifiable, Hashable, Sendable {
    let id: UUID
    let title: String
    let isFollowUp: Bool
    let isOpen: Bool
    let isNeededFirst: Bool
    /// When it was done (closed), for a done one.
    var doneOn: Date?
    /// The day it is due by, when set.
    var dueOn: Date?

    var kindTitle: String { isFollowUp ? "Follow-up" : "Practice" }
}

/// One child's facts, read from the notebook.
nonisolated struct ReadyCheckChild: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    /// The lesson before in the strand, by name; nil at the start of a strand.
    var previousLesson: String?
    /// The day she had it; nil when she didn't.
    var previousGivenOn: Date?
    /// Shaky on the lesson before.
    var shaky = false
    var work: [ReadyCheckWork] = []

    var hadPrevious: Bool { previousLesson == nil || previousGivenOn != nil }
    var openWork: [ReadyCheckWork] { work.filter(\.isOpen) }

    /// Her readiness, by the rules in the file header.
    func readiness(exempt: Bool) -> LessonReadiness {
        if exempt { return .ready }
        if !hadPrevious || openWork.contains(where: \.isNeededFirst) { return .notYet }
        if shaky || !openWork.isEmpty { return .almost }
        return .ready
    }

    /// Why she isn't ready, in a sentence; nil when she is.
    func reason(exempt: Bool) -> String? {
        guard !exempt else { return nil }
        if !hadPrevious { return "\(name) missed the lesson before." }
        if let needed = openWork.first(where: \.isNeededFirst) {
            return "\(name)'s \(needed.kindTitle.lowercased()) is needed first."
        }
        if let open = openWork.first {
            return "\(name) still has \(open.kindTitle.lowercased()) open."
        }
        if shaky, let previousLesson { return "\(name) was shaky on \(previousLesson)." }
        return nil
    }
}

/// The whole check for one lesson.
nonisolated struct LessonReadyCheck: Sendable {
    let children: [ReadyCheckChild]
    /// A fixed adolescent math group or a one-child catch-up: no warnings.
    let exempt: Bool

    /// From this many children, the ready ones fold into one line.
    static let foldFrom = 9

    var readyCount: Int { children.filter { $0.readiness(exempt: exempt) == .ready }.count }

    /// "2 of 4 ready".
    var summary: String { "\(readyCount) of \(children.count) ready" }

    /// "Noa's practice is needed first. Avital still has follow-up open."
    var reasons: String {
        children
            .sorted { $0.readiness(exempt: exempt) < $1.readiness(exempt: exempt) }
            .compactMap { $0.reason(exempt: exempt) }
            .joined(separator: " ")
    }

    /// Whether the ready children fold into one line.
    var folds: Bool { children.count >= Self.foldFrom }

    /// The children not ready (Not yet first), shown under a fold.
    var exceptions: [ReadyCheckChild] {
        children.filter { $0.readiness(exempt: exempt) != .ready }
            .sorted { $0.readiness(exempt: exempt) < $1.readiness(exempt: exempt) }
    }

    /// The children who are Not yet: "Give it without <them>".
    var notYet: [ReadyCheckChild] { children.filter { $0.readiness(exempt: exempt) == .notYet } }
}

// MARK: - Reading the notebook

@MainActor
extension LessonReadyCheck {

    /// The check for `lesson` with `childIDs`. `names` gives each child's
    /// short name; Shaky is read from Up next's marks in `context`.
    static func load(
        lesson: CDLesson, childIDs: [UUID], names: (UUID) -> String, lessons: [CDLesson],
        context: NSManagedObjectContext, mergedClasses: MergedClassesResolved? = nil
    ) -> LessonReadyCheck {
        let ledger = UpNextLedger.synced.withRecords(in: context)
        let strand = LessonOrder.subArea(of: lesson, in: lessons)
        let index = strand.firstIndex { $0.id == lesson.id } ?? 0
        let before = strand.prefix(index).filter { !$0.isTeacherNote }
        let previous = before.last
        let strandIDs = Set(before.compactMap { $0.id?.uuidString })
        let children = childIDs.map(\.uuidString)

        let given = previous?.id.map {
            PresentationRecordIndex(lessonIDs: [$0.uuidString], students: Set(children), in: context)
                .givenByLesson[$0.uuidString] ?? [:]
        } ?? [:]
        let work = strandWork(
            children: children, lessons: strandIDs, previous: previous?.id, current: lesson.id?.uuidString,
            in: context
        )

        let facts = childIDs.map { id -> ReadyCheckChild in
            let child = id.uuidString
            var facts = ReadyCheckChild(id: child, name: names(id))
            if let previous, let previousID = previous.id?.uuidString {
                facts.previousLesson = previous.name
                facts.previousGivenOn = given[child]?.days.max()
                facts.shaky = ledger.shaky(for: child)[previousID.uppercased()] != nil
            }
            facts.work = work[child] ?? []
            return facts
        }
        return LessonReadyCheck(
            children: facts,
            exempt: childIDs.count == 1 || isOtherClassGroup(
                lesson: lesson, childIDs: childIDs,
                mergedClasses: mergedClasses ?? MergedClassesAddOn.resolved(in: context), in: context
            )
        )
    }

    /// Her practice and follow-up on the strand: every open piece on a lesson
    /// before this one, the done ones on the lesson just before, and open
    /// Needed-first work on this lesson itself (a More practice answer when
    /// she wasn't ready for it, which holds her until it's done).
    private static func strandWork(
        children: [String], lessons: Set<String>, previous: UUID?, current: String?,
        in context: NSManagedObjectContext
    ) -> [String: [ReadyCheckWork]] {
        let lessons = lessons.union([current].compactMap { $0 })
        guard !children.isEmpty, !lessons.isEmpty else { return [:] }
        let request = CDFetchRequest(CDWorkModel.self)
        request.predicate = NSPredicate(
            format: "studentID IN %@ AND lessonID IN %@ AND kindRaw IN %@",
            children, Array(lessons),
            [WorkKind.practiceLesson.rawValue, WorkKind.followUpAssignment.rawValue]
        )
        var result: [String: [ReadyCheckWork]] = [:]
        for row in context.safeFetch(request) where !row.isDeleted {
            let isOpen = row.status.isOpen
            if row.lessonID == current, !(isOpen && row.isNeededFirst) { continue }
            guard isOpen || row.lessonID == previous?.uuidString else { continue }
            let work = ReadyCheckWork(
                id: row.id ?? UUID(), title: row.title, isFollowUp: row.kind == .followUpAssignment,
                isOpen: isOpen, isNeededFirst: row.isNeededFirst,
                doneOn: isOpen ? nil : row.completedAt, dueOn: row.dueAt
            )
            result[row.studentID, default: []].append(work)
        }
        return result.mapValues { list in
            list.sorted { ($0.isOpen ? 1 : 0, $0.title) < ($1.isOpen ? 1 : 0, $1.title) }
        }
    }

    /// A lesson for the other class only, in one of the subjects Up next
    /// plans for them, while the Merged classes add-on is on: their own group.
    private static func isOtherClassGroup(
        lesson: CDLesson, childIDs: [UUID], mergedClasses: MergedClassesResolved, in context: NSManagedObjectContext
    ) -> Bool {
        guard mergedClasses.isOn, !childIDs.isEmpty,
              let subject = UpNextSubject.subject(forArea: lesson.area),
              mergedClasses.settings.subjects.contains(subject) else { return false }
        let students = DataQueryService(context: context).fetchStudents(ids: Set(childIDs))
        let level = mergedClasses.settings.level
        return !students.isEmpty && students.allSatisfy { $0.level == level }
    }
}
