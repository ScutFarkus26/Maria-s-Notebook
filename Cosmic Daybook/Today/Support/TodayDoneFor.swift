// TodayDoneFor.swift
// Done for the Morning and Done for the Day (plan "Done for the morning").
//
// Done for the Morning moves today's morning lessons and meetings that
// aren't given, started or held to this afternoon: a lesson's slot moves to
// the afternoon half (a set morning time is cleared, since it must move), a
// pinned morning meeting is unpinned, and the morning is marked over for Up
// next (`UpNextLedger.morningOver`), so nothing is timed on today before noon.
// The moved lessons go first in Up next's order. Room is checked with Up
// next's own timing, time only (`noRoom`): one with no room before clean-up
// goes to the next school day's morning instead.
//
// Done for the Day moves every lesson and meeting not given, started or held
// today to the next school day's morning, first in Up next's order; meetings
// lose their time there and Today places them.
//
// Both are the guide's own ask, after one confirm sheet; everything goes in
// one save, and the receipt puts it all back for the toast's Undo.

import CoreData
import Foundation

enum TodayDoneFor {

    enum Kind: Hashable {
        case morning, day
    }

    /// Each description is shown as is in Today's toast.
    enum MoveError: LocalizedError {
        case saveFailed
        case undoSaveFailed

        var errorDescription: String? {
            switch self {
            case .saveFailed: "Couldn't move today's lessons. Nothing changed. Try again."
            case .undoSaveFailed: "Couldn't put today's lessons back. Try again."
            }
        }
    }

    // MARK: - What moves

    /// The lessons and meetings a move takes.
    struct Moving {
        var lessons: [CDLessonAssignment] = []
        var meetings: [CDScheduledMeeting] = []

        var isEmpty: Bool { lessons.isEmpty && meetings.isEmpty }
    }

    /// What moves, from Today's halves: the morning's (or the whole day's)
    /// lessons not given and not started (`started`: upper-cased plan ids),
    /// and its meetings not yet held. Today's order is kept.
    static func moving(
        _ kind: Kind, halves: TodayDayHalves.Split<AgendaItem>, started: Set<String>
    ) -> Moving {
        var result = Moving()
        for item in kind == .morning ? halves.morning : halves.all {
            switch item {
            case .lesson(let plan):
                guard !plan.isPresented, !plan.isDeleted else { continue }
                if let id = plan.id?.uuidString.uppercased(), started.contains(id) { continue }
                result.lessons.append(plan)
            case .meeting(let meeting):
                guard !meeting.isDeleted else { continue }
                result.meetings.append(meeting)
            default:
                continue
            }
        }
        return result
    }

    /// When the afternoon starts: the end of the class block that spans
    /// noon (lunch), else noon.
    static func afternoonStart(_ day: UpNextTimingDay) -> Int {
        let noon = ScheduleDayHalf.noon
        let lunch = day.classBlocks.filter { $0.start <= noon && $0.end > noon }.map(\.end).max()
        return lunch ?? noon
    }

    // MARK: - Room this afternoon

    /// One lesson as the room check reads it.
    struct Slot: Hashable {
        let id: String
        /// Upper-cased child ids.
        let children: Set<String>
        /// Minutes.
        let length: Int
        /// A time set on it (minutes after midnight).
        var setMinute: Int?
    }

    /// The moved lessons with no room this afternoon: Up next's timing
    /// (`UpNextTiming`) on `day` from noon (or now, when later), the moved
    /// lessons first, then the afternoon's own. Time is the only limit: the
    /// one-lesson-a-half rule is the sheet's warning, not a reason to move.
    static func noRoom(moving: [Slot], staying: [Slot], day: UpNextTimingDay, nowMinute: Int) -> Set<String> {
        guard !moving.isEmpty else { return [] }
        var day = day
        day.onePerHalf = false
        let items = moving.map {
            UpNextTimingItem(id: $0.id, children: $0.children, length: $0.length, plannedDay: day.day)
        } + staying.map {
            UpNextTimingItem(
                id: $0.id, children: $0.children, length: $0.length, plannedDay: day.day, setMinute: $0.setMinute
            )
        }
        let timing = UpNextTiming.schedule(
            items, days: [day], nowMinute: max(nowMinute, ScheduleDayHalf.noon)
        )
        let ids = Set(moving.map(\.id))
        return Set(timing.items.filter { ids.contains($0.id) && $0.dayIndex == nil }.map(\.id))
    }

    // MARK: - Two in one half

    /// A lesson as the double check reads it.
    struct Group: Hashable {
        let id: String
        let lessonName: String
        /// Upper-cased child ids.
        let children: Set<String>
    }

    /// Children who would have two lessons in the half, with one of them
    /// moved there: "Tzofia S would have Homophones and Fractions this
    /// afternoon." `allowed` children (a special case lets them) aren't
    /// named. Also the ids of the moved lessons that make a double.
    static func doubles(
        moving: [Group], others: [Group], names: [String: String], allowed: Set<String> = [], when: String
    ) -> (lines: [String], ids: Set<String>) {
        let movingIDs = Set(moving.map(\.id))
        let all = moving + others
        var lines: [String] = []
        var ids = Set<String>()
        let children = Set(moving.flatMap(\.children)).subtracting(allowed)
        let ordered = children.sorted { (names[$0] ?? $0, $0) < (names[$1] ?? $1, $1) }
        for child in ordered {
            let theirs = all.filter { $0.children.contains(child) }
            guard theirs.count >= 2, theirs.contains(where: { movingIDs.contains($0.id) }) else { continue }
            ids.formUnion(theirs.map(\.id).filter(movingIDs.contains))
            let lessons = PresentationSessionSummary.list(theirs.map(\.lessonName))
            lines.append("\(names[child] ?? "A child") would have \(lessons) \(when).")
        }
        return (lines, ids)
    }

    /// "4 lessons and 1 meeting", "1 lesson", "2 meetings", "".
    static func counted(lessons: Int, meetings: Int) -> String {
        var parts: [String] = []
        if lessons > 0 { parts.append(UpNextWords.count(lessons, "lesson", "lessons")) }
        if meetings > 0 { parts.append(UpNextWords.count(meetings, "meeting", "meetings")) }
        return parts.joined(separator: " and ")
    }

}
