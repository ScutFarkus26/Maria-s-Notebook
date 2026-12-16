// TodayDoneFor+Proposal.swift
// What Done for the Morning or Done for the Day's sheet asks about, and what
// the move then does (plan "Done for the morning").

import CoreData
import Foundation

extension TodayDoneFor {

    /// What the sheet asks about and the move does.
    struct Proposal: Identifiable {
        let id = UUID()
        let kind: Kind
        let today: Date
        /// The next school day (start of day).
        let nextDay: Date
        /// "tomorrow", "Monday".
        var nextDayName = "tomorrow"
        var lessons: [CDLessonAssignment] = []
        var meetings: [CDScheduledMeeting] = []
        /// Morning only: lessons with no room this afternoon, which go to
        /// the next school day instead.
        var noRoom: Set<NSManagedObjectID> = []
        /// Morning only: lessons that give a child two this afternoon; moving
        /// pins them on Up next's list so they stay.
        var pinning: Set<NSManagedObjectID> = []
        /// "Tzofia S would have … this afternoon."
        var doubleLines: [String] = []
        /// Each lesson's place on Up next's list, by plan.
        var tokens: [NSManagedObjectID: UpNextToken] = [:]
        /// Up next's list as it stands, first to last.
        var currentOrder: [UpNextToken] = []
        /// "Stamp Game · Maya S, Theo R", by plan; "Meeting with Maya S", by meeting.
        var lessonLines: [NSManagedObjectID: String] = [:]
        var meetingLines: [NSManagedObjectID: String] = [:]

        var movingToAfternoon: [CDLessonAssignment] {
            kind == .morning ? lessons.filter { !noRoom.contains($0.objectID) } : []
        }

        var movingToNextDay: [CDLessonAssignment] {
            kind == .morning ? lessons.filter { noRoom.contains($0.objectID) } : lessons
        }

        /// "this afternoon", "tomorrow morning", "Monday morning".
        var destination: String { kind == .morning ? "this afternoon" : "\(nextDayName) morning" }

        /// "Move 4 lessons and 1 meeting to this afternoon?"
        var question: String {
            let lessonCount = kind == .morning ? movingToAfternoon.count : lessons.count
            let what = TodayDoneFor.counted(lessons: lessonCount, meetings: meetings.count)
            if what.isEmpty {
                return "Move \(TodayDoneFor.counted(lessons: lessons.count, meetings: 0)) to \(nextDayName) morning?"
            }
            return "Move \(what) to \(destination)?"
        }

        /// "Moved 4 lessons and 1 meeting to this afternoon; 1 lesson to tomorrow".
        var doneLine: String {
            let lessonCount = kind == .morning ? movingToAfternoon.count : lessons.count
            var line = "Moved"
            let what = TodayDoneFor.counted(lessons: lessonCount, meetings: meetings.count)
            if !what.isEmpty { line += " \(what) to \(destination)" }
            let spilled = kind == .morning ? movingToNextDay.count : 0
            if spilled > 0 {
                line += (what.isEmpty ? " " : "; ")
                    + "\(TodayDoneFor.counted(lessons: spilled, meetings: 0)) to \(nextDayName)"
            }
            return line
        }
    }

}
