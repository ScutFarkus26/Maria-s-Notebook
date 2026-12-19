//
//  SchedulesSettingsWeek.swift
//  Cosmic Daybook
//
//  Settings › Schedules' week: each school day as its column shows it. The
//  day's blocks in time order, each marked as our class's own (lunch,
//  recess), another teacher's group or turn (in its lane's color), or a
//  change for that one date; and how much lesson time the day has: lessons
//  start to clean-up, less our class's blocks, as Up next reads them
//  (`UpNextTimingDays.classBlocks`). Plain values; only the view reads the store.
//

import Foundation

enum SchedulesSettingsWeek {

    /// How a block is drawn.
    enum Kind: Equatable {
        /// Our class's own (lunch, recess, quiet time): dashed grey.
        case classBlock
        /// Another teacher's group, or a turn in another room: its lane's color.
        case group(laneID: UUID)
        /// A block for one date only, or a weekly one changed for it: orange.
        case oneDay
    }

    /// One block in a day's column, and in the panel's "Already blocked" list.
    struct Entry: Identifiable, Equatable {
        let block: ScheduleDay.Block
        let kind: Kind
        /// "Lunch"; "A block" when it has no title.
        let title: String
        /// Whose it is ("Morah Devora · 3 children"); empty for our class.
        let who: String

        var id: UUID { block.id }
        var start: Int { block.values.startMinute }
        var end: Int { block.values.endMinute }
        /// "1:30–2:15".
        var timeText: String { TimetableDay.rangeText(block.values) }
    }

    // MARK: - A day's blocks

    /// The blocks `day` shows, in time order: every lane's own blocks (a
    /// turn is its room's block, listed once, under the room). Lessons are
    /// Up next's, not the week's, so they stay off.
    static func entries(_ day: ScheduleDay, names: [String: String]) -> [Entry] {
        let laneNames = Dictionary(
            day.lanes.map { ($0.lane.id, $0.lane.name.trimmed()) }, uniquingKeysWith: { first, _ in first }
        )
        return day.lanes.flatMap { lane in
            lane.items.compactMap { item -> Entry? in
                guard case .block(let block) = item.kind, block.values.lengthMinutes > 0 else { return nil }
                let isClass = lane.lane.kind == .room && !ScheduleDayResolver.isAdolescentRoom(lane.lane)
                    && block.teacherLaneID == nil && block.values.studentIDs.isEmpty
                let kind: Kind = block.isDayChange ? .oneDay : (isClass ? .classBlock : .group(laneID: lane.lane.id))
                let title = block.values.title.trimmed()
                return Entry(
                    block: block, kind: kind, title: title.isEmpty ? "A block" : title,
                    who: isClass ? "" : who(block, lane: lane.lane, laneNames: laneNames, names: names)
                )
            }
        }
        .sorted { lhs, rhs in
            if lhs.start != rhs.start { return lhs.start < rhs.start }
            if lhs.end != rhs.end { return lhs.end < rhs.end }
            return lhs.title < rhs.title
        }
    }

    /// "Morah Devora · Maya S, Ezra K": whose lane (or who teaches a room's
    /// block), then the children, named up to three.
    private static func who(
        _ block: ScheduleDay.Block, lane: TimetableLaneSnapshot, laneNames: [UUID: String], names: [String: String]
    ) -> String {
        let person: String
        if lane.kind == .person {
            person = lane.name.trimmed()
        } else if let teacher = block.teacherLaneID {
            person = laneNames[teacher] ?? ""
        } else {
            person = block.values.teacherName.trimmed()
        }
        let children = block.values.studentIDs
        let childText: String
        switch children.count {
        case 0: childText = lane.kind == .room && person.isEmpty ? lane.name.trimmed() : ""
        case 1...3: childText = children.map { names[$0.uppercased()] ?? "a child" }.joined(separator: ", ")
        default: childText = "\(children.count) children"
        }
        return [person, childText].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    // MARK: - Free time

    /// The minutes from `start` to `cleanUp` that no stretch in `busy`
    /// covers: each stretch is cut to the day, and stretches that overlap
    /// count once.
    static func freeMinutes(start: Int, cleanUp: Int, busy: [Range<Int>]) -> Int {
        guard cleanUp > start else { return 0 }
        let clipped = busy
            .compactMap { stretch -> Range<Int>? in
                let from = max(stretch.lowerBound, start)
                let until = min(stretch.upperBound, cleanUp)
                return until > from ? from..<until : nil
            }
            .sorted { $0.lowerBound < $1.lowerBound }
        var covered = 0
        var reach = start
        for stretch in clipped {
            let from = max(stretch.lowerBound, reach)
            if stretch.upperBound > from {
                covered += stretch.upperBound - from
                reach = stretch.upperBound
            }
        }
        return max(0, cleanUp - start - covered)
    }

    /// A school day's lesson time: from its start to clean-up, less our
    /// class's blocks that day (one-day blocks and that day's changes
    /// included). Nil on a day with no school.
    static func freeMinutes(_ day: ScheduleDay, times: UpNextLedger.DayTimes) -> Int? {
        guard day.isSchoolDay else { return nil }
        let busy = UpNextTimingDays.classBlocks(day).map { $0.start..<max($0.start, $0.end) }
        return freeMinutes(start: times.start, cleanUp: times.cleanUp, busy: busy)
    }

    /// "3 hr 30 free", "4 hr free", "45 min free", "No lesson time".
    static func freeText(_ minutes: Int) -> String {
        guard minutes > 0 else { return "No lesson time" }
        let hours = minutes / 60
        let rest = minutes % 60
        switch (hours, rest) {
        case (0, _): return "\(rest) min free"
        case (_, 0): return "\(hours) hr free"
        default: return "\(hours) hr \(rest) free"
        }
    }
}
