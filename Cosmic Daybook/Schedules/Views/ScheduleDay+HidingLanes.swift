// ScheduleDay+HidingLanes.swift
// The day as the Schedules page shows it with some lanes left off (the
// Kodesh teacher's, while the Jewish school add-on's Kodesh part is off).
// The day is worked out with every lane first, so the warnings and the
// change count still read them; only the columns go.

import Foundation

extension ScheduleDay {

    func hidingLanes(_ ids: Set<UUID>) -> ScheduleDay {
        guard !ids.isEmpty, lanes.contains(where: { ids.contains($0.id) }) else { return self }
        var day = ScheduleDay(
            day: day, isSchoolDay: isSchoolDay, lanes: lanes.filter { !ids.contains($0.id) },
            changeCount: changeCount, warnings: warnings
        )
        day.cancelledBlocks = cancelledBlocks.filter { !ids.contains($0.laneID) }
        day.childrenAway = childrenAway
        day.setAsideLessons = setAsideLessons
        return day
    }
}
