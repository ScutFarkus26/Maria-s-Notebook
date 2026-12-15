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

    /// Up next's proposed day for a lesson not on a day yet, and the half of
    /// the day it would go in: a suggestion until Looks Good writes it.
    var suggestedDay: Date?
    var suggestedHalf: UpNextHalf?

    /// The day to show: the planned one, else the suggestion.
    var shownDay: Date? { day ?? suggestedDay }
    var isSuggested: Bool { day == nil && suggestedDay != nil }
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
        var lines: [WhatsNextChild] = children.map { child in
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
        if let nextID = next?.id { suggestDays(&lines, nextLessonID: nextID, context: context) }
        return lines
    }

    // MARK: - Up next's proposed day

    /// How far ahead Up next looks for a day: two school weeks.
    static let suggestWeekdays = 10

    /// For each plan of the next lesson that isn't on a day yet, the day Up
    /// next would give it: its own planner run over the coming school days
    /// (Danny's rules, Settings › Up next, special cases, who is away), read
    /// and never written. The group is kept together: the plan goes on the
    /// day that holds most of its children (the earlier on a tie), since one
    /// plan is one lesson. Today is skipped, so work has a day to be due.
    /// Nothing is proposed when Up next doesn't carry the lesson in that time
    /// (a subject it doesn't plan, a strand someone else picks).
    static func suggestDays(
        _ lines: inout [WhatsNextChild], nextLessonID: UUID, context: NSManagedObjectContext,
        now: Date = Date(), calendar: Calendar = AppCalendar.shared
    ) {
        let undated = lines.filter { !$0.isNotReady && $0.day == nil && $0.planObjectID != nil }
        guard !undated.isEmpty else { return }
        let days = engineDays(for: nextLessonID, context: context, now: now, calendar: calendar)
        guard !days.isEmpty else { return }
        let plans = Dictionary(grouping: undated, by: { $0.planObjectID! })
        for (planID, children) in plans {
            guard let choice = groupDay(children: children.map(\.id), days: days) else { continue }
            let due = PracticeCheckInTiming.schoolDay(before: choice.day, in: context)
            for index in lines.indices where lines[index].planObjectID == planID && lines[index].day == nil {
                lines[index].suggestedDay = choice.day
                lines[index].suggestedHalf = choice.half
                lines[index].dueDay = due
            }
        }
    }

    /// child → (day, half) of the first coming school day Up next gives her
    /// `lessonID`, today left out.
    static func engineDays(
        for lessonID: UUID, context: NSManagedObjectContext, now: Date, calendar: Calendar
    ) -> [UUID: (day: Date, half: UpNextHalf)] {
        var loader = UpNextLoader(
            context: context, ledger: UpNextLedger.synced.forClass(of: context), calendar: calendar
        )
        loader.previewWeekdays = suggestWeekdays
        var loaded = loader.load(today: now)
        guard !loaded.input.children.isEmpty else { return [:] }
        // Today's picks are the Mac's to write; here they only count as taken.
        if !UpNextWriter.writesOnThisDevice { loaded.input.todayWritten = true }
        let result = UpNextEngine.plan(loaded.input)
        let today = calendar.startOfDay(for: now)
        var found: [UUID: (day: Date, half: UpNextHalf)] = [:]
        for day in result.preview.sorted(by: { $0.day < $1.day }) where day.day > today {
            for pick in day.picks where UUID(uuidString: pick.lessonID) == lessonID {
                for child in pick.children.compactMap(UUID.init(uuidString:)) where found[child] == nil {
                    found[child] = (day.day, pick.half)
                }
            }
        }
        return found
    }

    /// The day (and half) that holds most of `children`; the earlier on a tie.
    static func groupDay(
        children: [UUID], days: [UUID: (day: Date, half: UpNextHalf)]
    ) -> (day: Date, half: UpNextHalf)? {
        let placed = children.compactMap { days[$0] }
        let counts = Dictionary(grouping: placed, by: \.day)
        guard let best = counts.max(by: { lhs, rhs in
            lhs.value.count != rhs.value.count ? lhs.value.count < rhs.value.count : lhs.key > rhs.key
        }) else { return nil }
        let afternoons = best.value.filter { $0.half == .afternoon }.count
        let half: UpNextHalf = afternoons * 2 > best.value.count ? .afternoon : .morning
        return (best.key, half)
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
