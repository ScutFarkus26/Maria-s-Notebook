// TodayViewModel+MergedClasses.swift
// The Merged classes add-on on Today (plan "Merged classes add-on"): the
// teacher's time with the other class as one teal block with its lessons
// inside (`TodayMergedClassBlock`), and the Schedule section without the
// turn that block stands for. Nothing while the add-on is off: the gate is
// My Class's switch (`MergedClassesAddOn.shared`), never the Sample Class's
// made-up children. Attendance never reads any of it.

import Foundation

extension TodayViewModel {

    /// Sets the day's blocks and the Schedule section's rows (the turn a
    /// block stands for left out).
    func applyMergedClasses(day: Date, scheduleDay: ScheduleDay, lessons: [CDLessonAssignment]) {
        // Today can load before the scene's task reads My Class; read it now
        // so an unset switch that follows the notebook isn't off for a first load.
        if MergedClassesAddOn.shared.signals == nil, !UpNextLedger.isSampleClass(context) {
            MergedClassesAddOn.shared.refreshSignals(in: context, force: true)
        }
        let blocks = Self.mergedClassBlocks(
            day: day, scheduleDay: scheduleDay, lessons: lessons, studentsByID: studentsByID,
            calendar: AppCalendar.shared
        )
        if blocks != mergedClassBlocks { mergedClassBlocks = blocks }
        scheduleRows = Self.scheduleRows(
            TodayScheduleRows.rows(scheduleDay, students: studentsByID), scheduleDay: scheduleDay, blocks: blocks
        )
    }

    /// The day's blocks for the lessons on screen.
    static func mergedClassBlocks(
        day: Date, scheduleDay: ScheduleDay, lessons: [CDLessonAssignment],
        studentsByID: [UUID: CDStudent], calendar: Calendar,
        addOn: MergedClassesResolved = MergedClassesAddOn.shared.current
    ) -> [TodayMergedClassBlock] {
        guard addOn.isOn, scheduleDay.isSchoolDay else { return [] }
        let windows = MergedClassesWindows.windows(
            on: day, settings: addOn.settings, turns: AwayTimes.day(from: scheduleDay).turns,
            weeklyTurns: addOn.weeklyTurns, calendar: calendar
        )
        guard !windows.isEmpty else { return [] }
        let level = addOn.settings.level
        let others = Set(studentsByID.values.filter { $0.level == level }.compactMap { $0.id?.uuidString })
        let items = lessons.compactMap { assignment -> TodayMergedClassBlock.Lesson? in
            guard let id = assignment.id else { return nil }
            return TodayMergedClassBlock.Lesson(
                id: id, childIDs: assignment.resolvedStudentIDs.map(\.uuidString),
                startMinute: assignment.setTimeMinute(using: calendar)
            )
        }
        return TodayMergedClassBlock.make(
            isOn: true, windows: windows, lessons: items,
            otherClassIDs: others, joinsSometimes: addOn.settings.joinsSometimes
        )
    }

    /// The Schedule section's rows, less the turns a block stands for.
    static func scheduleRows(
        _ rows: [TodayScheduleRows.Row], scheduleDay: ScheduleDay, blocks: [TodayMergedClassBlock]
    ) -> [TodayScheduleRows.Row] {
        TodayMergedClassBlock.hidingTurns(
            rows, blocks: blocks, turnRooms: ScheduleDayResolver.turnRoomIDs(in: scheduleDay.lanes.map(\.lane))
        )
    }
}
