// UpNextMeetingBooking.swift
// Up next books the children due for a meeting (Danny, 2026-12-13: "Book
// due, overdue holds time"). On a school day's first look, on the device
// that adds Up next's picks (the Mac), before the picks are timed: each
// enrolled child due on her meeting rhythm, here today and not booked
// already gets a meeting today with no set time. Today puts it in a free
// gap; once she is overdue it holds its 10 minutes and the lessons are
// planned around it (`MeetingRequests`). A child left unmet is booked again
// on the next school day's first look (her old booking moves).
//
// The rule is `MeetingDueBooking.toBook`; this only reads and writes.

import CoreData
import Foundation
import OSLog

@MainActor
enum UpNextMeetingBooking {

    private static let logger = Logger(subsystem: "CosmicDaybook", category: "UpNextMeetingBooking")

    /// Books today's due children and saves. Returns how many it booked.
    @discardableResult
    static func bookDue(today: Date, absent: Set<String>, in context: NSManagedObjectContext) -> Int {
        let day = AppCalendar.startOfDay(today)
        let students = DataQueryService(context: context).fetchAllStudents(excludeWithdrawn: true)
            .filter { MeetingRhythm.days(for: $0, now: today) != nil }
        guard !students.isEmpty else { return 0 }
        let statuses = MeetingRhythm.statuses(for: students, now: today, in: context)
        let ahead = childrenBooked(from: day, in: context)
        let children: [MeetingDueBooking.Child] = students.compactMap { student in
            guard let id = student.id, let status = statuses[id] else { return nil }
            return MeetingDueBooking.Child(
                id: id, status: status, isAbsent: absent.contains(id.uuidString.uppercased()),
                hasBookingAhead: ahead.contains(id)
            )
        }
        let due = MeetingDueBooking.toBook(children)
        guard !due.isEmpty else { return 0 }
        for id in due {
            MeetingScheduler.bookMeeting(studentID: id, date: day, context: context)
        }
        guard context.safeSave() else {
            logger.error("Couldn't save the due meetings Up next booked")
            return 0
        }
        return due.count
    }

    /// The children with a booking on `day` or later, their own or a group's.
    private static func childrenBooked(from day: Date, in context: NSManagedObjectContext) -> Set<UUID> {
        let request = CDFetchRequest(CDScheduledMeeting.self)
        request.predicate = NSPredicate(format: "date >= %@", day as NSDate)
        return Set(context.safeFetch(request).flatMap { $0.allStudentIDs.compactMap(UUID.init(uuidString:)) })
    }
}
