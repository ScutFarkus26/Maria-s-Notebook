//
//  UpNextYearPlanFollow.swift
//  Cosmic Daybook
//
//  The year plan follows what happened (Up next trial). When a child is given
//  a lesson, or marked not ready for it, her later targets in that sequence
//  re-date themselves from that day by their own spacing, and only ever
//  later: a target already after its new day stays put. Not ready also moves
//  the lesson's own target, when it is due, to the next school day.
//
//  It changes only planned targets' dates. It never promotes, skips or
//  removes one, and the Up next picker ignores the year plan.
//

import CoreData
import Foundation

enum UpNextYearPlanFollow {

    /// Returns how many targets moved. The caller saves.
    @discardableResult
    static func follow(
        childID: String, lessonID: String, on day: Date, notReady: Bool, in context: NSManagedObjectContext
    ) -> Int {
        let request = CDFetchRequest(CDYearPlanEntry.self)
        request.predicate = NSPredicate(format: "studentID ==[c] %@", childID)
        let entries = context.safeFetch(request).filter { !$0.isDeleted }
        guard let anchor = entries.first(where: { $0.lessonID.caseInsensitiveCompare(lessonID) == .orderedSame })
        else { return 0 }

        var moved = 0
        var cursor = AppCalendar.startOfDay(day)
        if notReady {
            let next = YearPlanPacing.advance(from: cursor, bySchoolDays: 1, in: context)
            if anchor.isPlanned, let planned = anchor.plannedDate, planned < next {
                anchor.plannedDate = next
                anchor.modifiedAt = Date()
                moved += 1
            }
            cursor = max(next, anchor.plannedDate.map(AppCalendar.startOfDay) ?? next)
        }
        let later = entries
            .filter {
                $0.isPlanned && $0.sequenceGroupKey == anchor.sequenceGroupKey
                    && $0.orderInSequence > anchor.orderInSequence
            }
            .sorted { $0.orderInSequence < $1.orderInSequence }
        for entry in later {
            let earliest = YearPlanPacing.advance(from: cursor, bySchoolDays: entry.spacingSchoolDays, in: context)
            if let planned = entry.plannedDate, AppCalendar.startOfDay(planned) < earliest {
                entry.plannedDate = earliest
                entry.modifiedAt = Date()
                moved += 1
            }
            cursor = entry.plannedDate.map(AppCalendar.startOfDay) ?? earliest
        }
        return moved
    }
}
