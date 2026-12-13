// LessonFlowLater.swift
// The ready check's "Or later" and "Give it without <child>" (plan "Giving a
// lesson", step 3). Later moves the lesson to this afternoon, the next
// school day, two school days on, or a day picked; Up next's running list
// times it from there. Without takes the children who aren't ready off the
// plan onto an undated plan of their own (Next up), as Not ready does at
// Finish, so they're first in line for it. Neither saves.

import CoreData
import Foundation

enum LessonFlowLater: Hashable {
    case thisAfternoon, tomorrow, inTwoDays
    case day(Date)

    /// The day the lesson moves to, from `today`.
    @MainActor
    func day(from today: Date, context: NSManagedObjectContext) -> Date {
        let calendar = AppCalendar.shared
        let today = calendar.startOfDay(for: today)
        let next = { (day: Date) in SchoolCalendarService.shared.nextSchoolDaySync(after: day, using: context) }
        return switch self {
        case .thisAfternoon: today
        case .tomorrow: next(today)
        case .inTwoDays: next(next(today))
        case .day(let day): calendar.startOfDay(for: day)
        }
    }

    /// "This afternoon", "Tomorrow", "Thursday".
    @MainActor
    func line(from today: Date, context: NSManagedObjectContext) -> String {
        if self == .thisAfternoon { return "Moved to this afternoon" }
        let day = day(from: today, context: context)
        return "Moved to " + TodayBumpDay.name(for: day, today: today, calendar: AppCalendar.shared)
    }

    /// Moves the plan. This afternoon goes to the start of the afternoon half.
    @MainActor
    func apply(to plan: CDLessonAssignment, today: Date = Date(), context: NSManagedObjectContext) {
        let calendar = AppCalendar.shared
        let day = day(from: today, context: context)
        if self == .thisAfternoon {
            let afternoon = calendar.date(
                bySettingHour: DayPeriod.afternoon.baseHour, minute: 0, second: 0, of: day
            ) ?? day
            plan.schedule(for: afternoon, using: calendar)
        } else {
            plan.schedule(onDay: day, keepingTimeUsing: calendar)
        }
    }

    /// Takes `children` off `plan` onto an undated plan of their own.
    @MainActor
    static func takeOff(_ children: Set<UUID>, from plan: CDLessonAssignment, context: NSManagedObjectContext) {
        guard let lesson = plan.lesson else { return }
        let keeping = plan.resolvedStudentIDs.filter { !children.contains($0) }
        guard !children.isEmpty, !keeping.isEmpty else { return }
        _ = PresentationRecorder.keepOnPlan(
            children, takenOffOf: plan, lesson: lesson, keeping: keeping, context: context
        )
    }
}
