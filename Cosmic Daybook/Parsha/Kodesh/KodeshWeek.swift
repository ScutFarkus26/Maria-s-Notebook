// KodeshWeek.swift
// The Kodesh teacher's week for the This week sheet (plan "Jewish school
// add-on", Kodesh schedule): each school day of the week, her groups (the
// blocks in her lane and the turns she teaches in a room), who is in each,
// and who is out: her, or children in her groups who are absent or leave
// early. Read from the Schedules timetable the way the Schedules page reads
// it (`ScheduleDayResolver`); nothing here is stored.

import CoreData
import Foundation

struct KodeshWeek {

    struct Group: Identifiable {
        let id: UUID
        /// "Kodesh", "Reading".
        let title: String
        /// "12:00–1:30".
        let time: String
        /// Short names.
        let children: [String]
        /// Changed or added for that day only.
        let isChanged: Bool
    }

    struct Day: Identifiable {
        let date: Date
        /// She is out that day.
        let teacherIsOut: Bool
        let groups: [Group]
        /// Children in her groups who are away: "Maya S (absent)", "Eli R (leaves 11:30)".
        let childrenOut: [String]
        var id: Date { date }
    }

    let teacherName: String
    let days: [Day]

    /// Her week holding `week`'s days (school days only), or nil when no
    /// lane is her.
    @MainActor
    static func load(
        week: JewishWeek, picked: String?, in context: NSManagedObjectContext,
        calendar: Calendar = AppCalendar.shared
    ) -> KodeshWeek? {
        guard let lane = KodeshTeacher.lane(picked: picked, in: context), let laneID = lane.id else { return nil }
        let first = calendar.startOfDay(for: week.sunday)
        let last = calendar.startOfDay(for: week.shabbat)
        let timetable = TimetableService.timetable(from: first, through: last, in: context, calendar: calendar)
        let nonSchool = SchoolDayChecker.nonSchoolDaySet(
            in: first..<TimetableService.dayAfter(last, calendar: calendar), using: context, calendar: calendar
        )
        let levels = ScheduleLessonPlan.studentLevels(in: context)
        let away = ScheduleChildrenAway.days(from: first, through: last, in: context, calendar: calendar)
        let names = SchedulesView.names(DataQueryService(context: context).fetchAllStudents(excludeTest: false))
        let days = SchedulesPageModel.weekDays(containing: week.sunday, calendar: calendar)
            .filter { !nonSchool.contains(calendar.startOfDay(for: $0)) }
            .compactMap { date -> Day? in
                let resolved = ScheduleDayResolver.resolve(ScheduleDayResolver.Input(
                    day: date, lanes: timetable.lanes, blocks: timetable.blocks, changes: timetable.changes,
                    lessons: [], studentLevels: levels, isSchoolDay: true,
                    childrenAway: away[calendar.startOfDay(for: date)] ?? [], calendar: calendar
                ))
                return day(resolved, laneID: laneID, names: names)
            }
        return KodeshWeek(teacherName: lane.name, days: days)
    }

    /// One day of hers, or nil when she has nothing that day.
    static func day(_ resolved: ScheduleDay, laneID: UUID, names: [String: String]) -> Day? {
        var seen = Set<UUID>()
        var blocks: [ScheduleDay.Block] = []
        for lane in resolved.lanes {
            for block in lane.items.compactMap(\.block)
            where (lane.id == laneID || block.teacherLaneID == laneID) && seen.insert(block.id).inserted {
                blocks.append(block)
            }
        }
        let teacherIsOut = resolved.lane(laneID)?.isOut ?? false
        guard !blocks.isEmpty || teacherIsOut else { return nil }
        blocks.sort { $0.values.startMinute < $1.values.startMinute }
        func name(_ id: String) -> String { names[id.uppercased()] ?? "A child" }
        let groups = blocks.map { block in
            Group(
                id: block.id, title: block.values.title.trimmed().isEmpty ? "Group" : block.values.title,
                time: TimetableDay.rangeText(block.values),
                children: block.studentIDs.map(name).sorted(), isChanged: block.isDayChange
            )
        }
        let inGroups = Set(blocks.flatMap(\.studentIDs).map { $0.uppercased() })
        let childrenOut = resolved.childrenAway
            .filter { inGroups.contains($0.studentID) }
            .map { away in
                "\(name(away.studentID)) "
                    + (away.fromMinute.map { "(leaves \(TimetableDay.clockText($0)))" } ?? "(absent)")
            }
            .sorted()
        return Day(date: resolved.day, teacherIsOut: teacherIsOut, groups: groups, childrenOut: childrenOut)
    }
}
