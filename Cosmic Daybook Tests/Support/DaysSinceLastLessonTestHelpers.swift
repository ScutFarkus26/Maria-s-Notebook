import CoreData
import Foundation
@testable import CosmicDaybook

// Each child's school days since her last given lesson, the way the roster
// counted them for Today's old "need a lesson" card (removed 2026-12-06).
// Kept for the tests that check every reader of `DaysSinceLastLesson` agrees.

extension StudentsViewModel {

    /// School days since each student's last given lesson, or -1 for a child
    /// with none in the last year.
    static func computeDaysSinceLastLessonCache(
        for students: [CDStudent],
        using viewContext: NSManagedObjectContext,
        calendar: Calendar
    ) -> [UUID: Int] {
        let now = Date()
        let lastLessons = DaysSinceLastLesson.lastLessons(in: viewContext, now: now, calendar: calendar)
        var result: [UUID: Int] = [:]
        for student in students {
            guard let studentID = student.id else { continue }
            if let last = lastLessons[studentID] {
                result[studentID] = DaysSinceLastLesson.schoolDays(since: last.date, asOf: now, using: viewContext)
            } else {
                result[studentID] = -1
            }
        }
        return result
    }
}
