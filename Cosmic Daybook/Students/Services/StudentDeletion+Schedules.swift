//
//  StudentDeletion+Schedules.swift
//  Cosmic Daybook
//
//  A deleted child leaves the Schedules too: every timetable block, day's
//  change and booking that names her loses her (students essentials
//  2026-12-03, item 3).
//

import CoreData
import Foundation

extension StudentDeletion {

    /// Takes her out of every timetable block, day's change and booking, on
    /// every day. A departure does this from her first day gone on
    /// (`TimetableService.takeOutOfGroups`), splitting a weekly block so the
    /// earlier weeks keep her; a deleted child has no earlier weeks to keep,
    /// so each row is edited in place. A block or change left with no child
    /// stays (it is still the teacher's); a booking left with nobody goes, as
    /// it names a lesson for no one. These rows are in the classroom share,
    /// so the assistants' phones stop showing her too. Does not save.
    static func detachFromTimetable(
        _ idString: String, in context: NSManagedObjectContext, report: inout StudentDeletionReport
    ) {
        let now = Date()
        func remaining(_ ids: [String]) -> [String]? {
            let kept = ids.filter { $0.caseInsensitiveCompare(idString) != .orderedSame }
            return kept.count == ids.count ? nil : kept
        }
        func without(_ values: TimetableBlockValues) -> TimetableBlockValues? {
            guard let kept = remaining(values.studentIDs) else { return nil }
            var result = values
            result.studentIDs = kept
            return result
        }
        for block in context.safeFetch(CDFetchRequest(CDTimetableBlock.self)) where !block.isDeleted {
            guard let values = without(block.values) else { continue }
            TimetableService.touch(block, with: values, now: now)
            report.countDetached("TimetableBlock")
        }
        for change in context.safeFetch(CDFetchRequest(CDTimetableChange.self)) where !change.isDeleted {
            guard let values = without(change.values) else { continue }
            change.values = values
            change.modifiedAt = now
            report.countDetached("TimetableChange")
        }
        for booking in context.safeFetch(CDFetchRequest(CDTimetableBooking.self)) where !booking.isDeleted {
            guard let kept = remaining(booking.studentIDs) else { continue }
            if kept.isEmpty {
                context.delete(booking)
                report.countDeleted("TimetableBooking")
            } else {
                booking.studentIDs = kept
                booking.modifiedAt = now
                report.countDetached("TimetableBooking")
            }
        }
    }
}
