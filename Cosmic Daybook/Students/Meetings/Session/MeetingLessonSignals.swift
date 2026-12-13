// MeetingLessonSignals.swift
// "From her lessons since <last meeting>" at the top of a meeting (plan
// "Giving a lesson", step 9): what the "How did it go?" sheet recorded about
// her since then. Shaky and Not ready marks (with why), notes about her and
// the group notes of lessons she was in, and her Needed-first work still
// open, late first. Read once when the meeting opens.

import CoreData
import Foundation

/// What one line is about.
enum MeetingLessonSignalKind: Hashable { case shaky, notReady, note, work }

struct MeetingLessonSignals {

    struct Line: Identifiable, Hashable {
        let id = UUID()
        let kind: MeetingLessonSignalKind
        let text: String
        let day: Date?
    }

    var lines: [Line] = []
    var isEmpty: Bool { lines.isEmpty }

    /// "From her lessons since Dec 2", or "From her lessons" with no meeting yet.
    static func title(since: Date?) -> String {
        guard let since else { return "From her lessons" }
        return "From her lessons since \(since.formatted(.dateTime.month(.abbreviated).day()))"
    }

    @MainActor
    static func load(
        studentID: UUID, since: Date?, lessonsSince: [CDLessonAssignment], context: NSManagedObjectContext
    ) -> MeetingLessonSignals {
        let from = since.map(AppCalendar.startOfDay) ?? .distantPast
        let child = studentID.uuidString
        let ledger = UpNextLedger.synced.withRecords(in: context)
        let names = lessonNames(context: context)
        var lines: [Line] = []
        for (lesson, day) in ledger.shaky(for: child) where day >= from {
            lines.append(Line(kind: .shaky, text: "Shaky on \(names[lesson] ?? "a lesson")", day: day))
        }
        for (lesson, mark) in ledger.notReadyWhy(for: child) where mark.day >= from {
            let text = "Not ready for \(names[lesson] ?? "a lesson"): \(mark.reason.title.lowercased())"
            lines.append(Line(kind: .notReady, text: text, day: mark.day))
        }
        lines += notes(about: studentID, on: lessonsSince, since: from)
        lines += work(of: studentID, context: context)
        return MeetingLessonSignals(lines: lines.sorted { ($0.day ?? .distantPast) > ($1.day ?? .distantPast) })
    }

    /// Lesson id (upper case) → name.
    @MainActor
    private static func lessonNames(context: NSManagedObjectContext) -> [String: String] {
        Dictionary(
            SharedRecordReads.lessons(in: context).compactMap { lesson in
                lesson.id.map { ($0.uuidString.uppercased(), lesson.name) }
            },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// Notes on the lessons she was in since then: about her, or the group's.
    private static func notes(about child: UUID, on lessons: [CDLessonAssignment], since: Date) -> [Line] {
        lessons.flatMap { lesson in
            ((lesson.unifiedNotes as? Set<CDNote>) ?? []).compactMap { note -> Line? in
                guard !note.isDeleted, note.scope.applies(to: child),
                      (note.createdAt ?? .distantPast) >= since else { return nil }
                let body = note.body.trimmed()
                guard !body.isEmpty else { return nil }
                let name = lesson.lesson?.name ?? lesson.lessonTitleSnapshot ?? "A lesson"
                return Line(kind: .note, text: "\(name): \(body)", day: note.createdAt)
            }
        }
    }

    /// Her open Needed-first work, late ones saying so.
    @MainActor
    private static func work(of child: UUID, context: NSManagedObjectContext) -> [Line] {
        let request = CDFetchRequest(CDWorkModel.self)
        request.predicate = NSPredicate(
            format: "studentID == %@ AND scheduledReasonRaw == %@ AND statusRaw IN %@",
            child.uuidString, CDWorkModel.neededFirstReason, WorkStatus.openCases.map(\.rawValue)
        )
        let rows = context.safeFetch(request).filter { !$0.isDeleted }
        guard !rows.isEmpty else { return [] }
        let late = Set(NeededFirstWatch.late(in: context).map(\.id))
        return rows.map { row in
            Line(
                kind: .work,
                text: late.contains(row.objectID) ? "\(row.title): needed first, and late"
                    : "\(row.title): needed first",
                day: row.createdAt
            )
        }
    }
}
