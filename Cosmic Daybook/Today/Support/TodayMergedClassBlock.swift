// TodayMergedClassBlock.swift
// Today's teal block for the teacher's time with the other class (plan
// "Merged classes add-on"; mockups Main and TodayMini): "With the
// adolescents 10:15–11:00", with the day's small-group lessons for them
// inside. Worked out here from plain values so it is tested; the rows keep
// their place in the Lessons list and are drawn on a teal background, under
// one heading line on the first of them. Only while the add-on is on.

import Foundation

nonisolated struct TodayMergedClassBlock: Sendable, Equatable, Identifiable {
    /// "With the adolescents".
    let title: String
    /// "10:15–11:00".
    let timeText: String
    let half: DayPeriod
    let start: Int
    let end: Int
    /// The day's lessons inside it (lesson assignment ids), in no order.
    var lessonIDs: Set<UUID>

    var id: String { "\(start)-\(end)" }
    /// "With the adolescents 10:15–11:00".
    var heading: String { title + " " + timeText }

    /// A lesson on the day: its id, its children, and its set time, if any.
    nonisolated struct Lesson: Sendable, Equatable {
        let id: UUID
        let childIDs: [String]
        /// Minutes after midnight; nil for a lesson without a set time.
        var startMinute: Int?
    }

    /// The blocks on a day. Off, or no time with them that day: none. A
    /// lesson is inside when it has a child of the other class and every
    /// child is of the other class or joins sometimes; with a set time, the
    /// block it falls in (none when it falls in none), else the day's first.
    static func make(
        isOn: Bool, windows: [MergedClassWindow], lessons: [Lesson],
        otherClassIDs: Set<String>, joinsSometimes: Set<String>
    ) -> [TodayMergedClassBlock] {
        guard isOn, !windows.isEmpty else { return [] }
        let others = Set(otherClassIDs.map { $0.uppercased() })
        let allowed = others.union(joinsSometimes.map { $0.uppercased() })
        var blocks = windows.sorted { $0.start < $1.start }.map { window in
            TodayMergedClassBlock(
                title: window.title, timeText: window.rangeText,
                half: window.start < ScheduleDayHalf.noon ? .morning : .afternoon,
                start: window.start, end: window.end, lessonIDs: []
            )
        }
        for lesson in lessons {
            let children = lesson.childIDs.map { $0.uppercased() }
            guard children.contains(where: others.contains), children.allSatisfy(allowed.contains) else { continue }
            // A set time outside every block keeps the lesson where it is.
            let index: Int? = if let minute = lesson.startMinute {
                blocks.firstIndex { minute >= $0.start && minute < $0.end }
            } else {
                0
            }
            if let index { blocks[index].lessonIDs.insert(lesson.id) }
        }
        return blocks
    }

    /// The Schedule section's rows without the teacher's turn the block
    /// stands for: a row in one of `turnRooms` starting inside a block.
    @MainActor
    static func hidingTurns(
        _ rows: [TodayScheduleRows.Row], blocks: [TodayMergedClassBlock], turnRooms: Set<UUID>
    ) -> [TodayScheduleRows.Row] {
        guard !blocks.isEmpty, !turnRooms.isEmpty else { return rows }
        return rows.filter { row in
            !(turnRooms.contains(row.lane.id)
                && blocks.contains { row.startMinute >= $0.start && row.startMinute < $0.end })
        }
    }
}

extension Array where Element == TodayMergedClassBlock {
    /// The block a lesson row sits in, if any.
    func block(holding lessonID: UUID) -> TodayMergedClassBlock? {
        first { $0.lessonIDs.contains(lessonID) }
    }
}
