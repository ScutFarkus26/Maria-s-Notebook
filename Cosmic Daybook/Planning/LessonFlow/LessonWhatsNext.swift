// LessonWhatsNext.swift
// "What comes next" after Done on the "How did it go?" sheet (plan "Giving
// a lesson", step 5): for each child who took part, her next lesson in the
// strand and when it is planned, and the work from this lesson due before
// it; for each child who wasn't ready, why. The due day is the school day
// before that next lesson (`PracticeCheckInTiming.schoolDay(before:)`), worked
// out when asked, so moving the lesson moves the due day with it.

import CoreData
import Foundation

/// One child's line on What comes next.
struct WhatsNextChild: Identifiable, Hashable {
    let id: UUID
    let name: String
    /// Her next lesson in the strand, by name; nil at the end of a strand.
    var nextLesson: String?
    /// The plan it is on, when she has one, and its day (nil: not on a day yet).
    var planObjectID: NSManagedObjectID?
    var day: Date?
    /// Her open work from this lesson.
    var work: [String] = []
    /// Why she wasn't ready, for a child kept off the record.
    var notReady: NotReadyReason?
    var isNotReady = false

    /// The school day her work is due: the one before her next lesson.
    var dueDay: Date?
}

@MainActor
enum LessonWhatsNext {

    /// The lines for `children` after `lesson` was recorded.
    static func load(
        lesson: CDLesson, children: [(id: UUID, name: String)], notReady: [UUID: NotReadyReason?],
        context: NSManagedObjectContext
    ) -> [WhatsNextChild] {
        let catalog = SharedRecordReads.lessons(in: context)
        let next = PlanNextLessonService.findNextLesson(
            after: lesson, in: catalog, skipping: UpNextLedger.synced.notALessons
        )
        let plans = next?.id.map { PresentationNextLessonContext.unpresentedPlans(for: $0, in: context) } ?? []
        let work = openWork(from: lesson, for: children.map(\.id), in: context)
        return children.map { child in
            var line = WhatsNextChild(id: child.id, name: child.name)
            if let reason = notReady[child.id] {
                line.isNotReady = true
                line.notReady = reason
                return line
            }
            line.nextLesson = next?.name
            let plan = plans.filter { $0.resolvedStudentIDs.contains(child.id) }
                .min { ($0.scheduledFor ?? .distantFuture) < ($1.scheduledFor ?? .distantFuture) }
            line.planObjectID = plan?.objectID
            line.day = plan?.scheduledFor.map(AppCalendar.startOfDay)
            line.work = work[child.id] ?? []
            line.dueDay = line.day.map { PracticeCheckInTiming.schoolDay(before: $0, in: context) }
            return line
        }
    }

    /// Each child's open practice and follow-up on `lesson`, by title.
    private static func openWork(
        from lesson: CDLesson, for children: [UUID], in context: NSManagedObjectContext
    ) -> [UUID: [String]] {
        guard let lessonID = lesson.id?.uuidString, !children.isEmpty else { return [:] }
        let request = CDFetchRequest(CDWorkModel.self)
        request.predicate = NSPredicate(
            format: "lessonID == %@ AND studentID IN %@", lessonID, children.map(\.uuidString)
        )
        var result: [UUID: [String]] = [:]
        for row in context.safeFetch(request) where !row.isDeleted && row.status.isOpen {
            guard let child = UUID(uuidString: row.studentID) else { continue }
            result[child, default: []].append(row.isNeededFirst ? "\(row.title) (needed first)" : row.title)
        }
        return result.mapValues { $0.sorted() }
    }

    /// "Tomorrow", "Monday", else "Dec 18"; "Not on a day yet" for none.
    static func dayLine(_ day: Date?, today: Date = Date()) -> String {
        guard let day else { return "Not on a day yet" }
        let calendar = AppCalendar.shared
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInTomorrow(day) { return "Tomorrow" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: today), to: day).day ?? 0
        return days > 0 && days < 7
            ? day.formatted(.dateTime.weekday(.wide))
            : day.formatted(.dateTime.month(.abbreviated).day())
    }

    /// "Draw ten lines, due Friday" for one child's work.
    static func workLine(_ child: WhatsNextChild) -> String? {
        guard !child.work.isEmpty else { return nil }
        let due = child.dueDay.map { ", due \(dayLine($0))" } ?? ""
        return child.work.joined(separator: ", ") + due
    }
}
