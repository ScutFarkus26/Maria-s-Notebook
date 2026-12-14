// MeetingQuickDone.swift
// Done on a meeting row (plan "Meetings at times", Danny 2026-12-13: a quick
// Done with no notes is fine): she is met now, with nothing written. It files
// a finished meeting with empty notes, as `create_meeting_entry` does, so the
// meeting rhythm counts it, and completes her booking the way finishing the
// meeting does (`MeetingScheduler.completeBooking`). One save.

import CoreData
import Foundation

@MainActor
enum MeetingQuickDone {

    /// Marks her met now. False when the save failed (nothing is kept then).
    @discardableResult
    static func markMet(studentID: UUID, now: Date = Date(), context: NSManagedObjectContext) -> Bool {
        let transaction = ContextMutationTransaction(context: context)
        let entry = CDStudentMeeting(context: context)
        entry.studentIDUUID = studentID
        entry.date = now
        entry.completed = true
        _ = MeetingScheduler.completeBooking(studentID: studentID, heldOn: now, context: context)
        guard context.safeSave() else {
            transaction.rollback()
            return false
        }
        transaction.commit()
        return true
    }
}
