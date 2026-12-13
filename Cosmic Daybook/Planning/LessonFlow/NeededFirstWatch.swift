// NeededFirstWatch.swift
// Needed-first work that isn't done by its due day (plan "Giving a lesson",
// step 5). Work marked Needed first is due the school day before the
// child's next planned lesson in that strand. When that day has come and the
// work is still open, Up next's quiet notes say so and propose a later day
// for the lesson: the school day after the one it is planned for. Up next
// doesn't move the lesson itself; the guide does, from the lesson.
//
// Only Needed-first work is read here (one small fetch); other open work
// shows on the ready check as Almost, a warning and no more.

import CoreData
import Foundation

/// One piece of late Needed-first work.
struct NeededFirstLate: Identifiable, Hashable {
    let id: NSManagedObjectID
    let childName: String
    let work: String
    let lessonDay: Date
    let proposedDay: Date

    /// "Noa's Bead frame isn't done, and it's needed first. Her next lesson
    /// could move from Tuesday to Wednesday."
    var line: String {
        "\(childName)'s \(work) isn't done, and it's needed first. Her next lesson could move from "
            + "\(LessonWhatsNext.dayLine(lessonDay)) to \(LessonWhatsNext.dayLine(proposedDay))."
    }
}

@MainActor
enum NeededFirstWatch {

    /// The late Needed-first work on `today`, soonest lesson first.
    static func late(today: Date = Date(), in context: NSManagedObjectContext) -> [NeededFirstLate] {
        let request = CDFetchRequest(CDWorkModel.self)
        request.predicate = NSPredicate(
            format: "scheduledReasonRaw == %@ AND statusRaw IN %@",
            CDWorkModel.neededFirstReason, WorkStatus.openCases.map(\.rawValue)
        )
        let rows = context.safeFetch(request).filter { !$0.isDeleted }
        guard !rows.isEmpty else { return [] }
        let day = AppCalendar.startOfDay(today)
        let sequences = WorkToShowFirst.Sequences(lessons: SharedRecordReads.lessons(in: context))
        let names = Dictionary(
            DataQueryService(context: context)
                .fetchStudents(ids: Set(rows.compactMap { UUID(uuidString: $0.studentID) }))
                .compactMap { student in student.id.map { ($0, student.shortName) } },
            uniquingKeysWith: { first, _ in first }
        )
        var result: [NeededFirstLate] = []
        for work in rows {
            guard let child = UUID(uuidString: work.studentID),
                  let lessonDay = lessonDay(
                      after: work.lessonID, for: child, from: day, sequences: sequences, in: context
                  ),
                  PracticeCheckInTiming.schoolDay(before: lessonDay, in: context) <= day
            else { continue }
            let proposed = SchoolDayChecker.schoolDay(from: lessonDay, forward: true, using: context) ?? lessonDay
            result.append(NeededFirstLate(
                id: work.objectID, childName: names[child] ?? "A child", work: work.title,
                lessonDay: lessonDay, proposedDay: proposed
            ))
        }
        return result.sorted { ($0.lessonDay, $0.childName) < ($1.lessonDay, $1.childName) }
    }

    /// The day of the lesson a piece of work leads to for `child`: her next
    /// planned lesson later in the strand, or the same lesson planned again
    /// for her (she wasn't ready for it), whichever comes first.
    static func lessonDay(
        after lessonID: String, for child: UUID, from day: Date, sequences: WorkToShowFirst.Sequences,
        in context: NSManagedObjectContext
    ) -> Date? {
        let later = PracticeCheckInTiming.nextPlannedLessonDays(
            after: lessonID, from: day, for: [child], sequences: sequences, in: context
        )[child]
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(
            format: "lessonID == %@ AND scheduledFor >= %@", lessonID, AppCalendar.startOfDay(day) as NSDate
        )
        let again = context.safeFetch(request)
            .filter { !$0.isDeleted && !$0.isGiven && $0.resolvedStudentIDs.contains(child) }
            .compactMap { $0.scheduledFor.map(AppCalendar.startOfDay) }
            .min()
        return [later, again].compactMap { $0 }.min()
    }
}
