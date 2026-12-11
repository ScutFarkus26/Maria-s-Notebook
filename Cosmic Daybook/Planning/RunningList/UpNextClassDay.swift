//
//  UpNextClassDay.swift
//  Cosmic Daybook
//
//  Our class's own week, as Settings › Schedules shows it (plan "Up next
//  running list", step 1): the room lane the class's blocks are kept in,
//  its weekly blocks grouped by time and title ("Lunch 11:30–12:30,
//  Mon–Fri"), the other teachers' groups the children leave for, and the
//  three blocks Danny named (lunch, recess, quiet time), added on a tap.
//
//  The blocks are Schedules' own (`TimetableBlock`, in the classroom share):
//  every write goes through `TimetableService`, and the Daybook Assistant's
//  Schedule tab shows them too.
//

import CoreData
import Foundation

enum UpNextClassDay {

    /// One weekly block, or one repeated on several weekdays at the same
    /// time ("Lunch, 11:30–12:30, Mon–Fri").
    struct WeeklyRow: Identifiable, Hashable {
        let id: String
        let title: String
        let start: Int
        let end: Int
        /// The weekdays it is on, in week order.
        let weekdays: [Weekday]
        /// Whose it is: "Whole class", or the teacher and children.
        let who: String
        /// Our class's own block (editable here), rather than a group the children leave for.
        let isClassBlock: Bool
        /// The blocks it stands for.
        let blockIDs: [NSManagedObjectID]

        var timeText: String {
            "\(TimetableDay.clockText(start))–\(TimetableDay.clockText(end))"
        }

        var daysText: String { UpNextClassDay.daysText(weekdays) }
    }

    /// One of the blocks Danny named.
    struct StandardBlock {
        let title: String
        let start: Int
        let length: Int
    }

    /// The blocks Danny gave on 2026-12-10, every school day.
    static let standardBlocks: [StandardBlock] = [
        StandardBlock(title: "Lunch", start: 11 * 60 + 30, length: 60),
        StandardBlock(title: "Recess", start: 12 * 60 + 30, length: 30),
        StandardBlock(title: "Quiet time", start: 13 * 60, length: 30)
    ]

    static let schoolWeek: [Weekday] = [.monday, .tuesday, .wednesday, .thursday, .friday]

    /// The room lane our class's blocks are kept in: one named "Our class",
    /// else the first room that isn't the adolescent room.
    static func classLane(in context: NSManagedObjectContext) -> CDTimetableLane? {
        let rooms = TimetableService.lanes(in: context).filter { lane in
            guard let snapshot = TimetableLaneSnapshot(lane) else { return false }
            return snapshot.kind == .room && !ScheduleDayResolver.isAdolescentRoom(snapshot)
        }
        return rooms.first { $0.name.trimmed().caseInsensitiveCompare("Our class") == .orderedSame } ?? rooms.first
    }

    /// The standard blocks our class doesn't have yet (by title, any weekday).
    static func missingStandardBlocks(in context: NSManagedObjectContext) -> [String] {
        guard let lane = classLane(in: context) else { return standardBlocks.map(\.title) }
        let have = Set(TimetableService.blocks(of: lane, in: context).filter { $0.onDay == nil }
            .map { $0.title.trimmed().lowercased() })
        return standardBlocks.map(\.title).filter { !have.contains($0.lowercased()) }
    }

    /// Adds lunch, recess and quiet time to our class, Monday to Friday, each
    /// only if the class has no weekly block by that name. Makes the starter
    /// lanes first when Schedules has none. The caller saves. Returns how
    /// many blocks it added.
    @discardableResult
    static func addStandardBlocks(in context: NSManagedObjectContext, now: Date = Date()) -> Int {
        if TimetableService.lanes(in: context).isEmpty { TimetableService.makeStarterLanes(in: context, now: now) }
        guard let lane = classLane(in: context) else { return 0 }
        let missing = Set(missingStandardBlocks(in: context))
        var added = 0
        for block in standardBlocks where missing.contains(block.title) {
            added += TimetableService.addBlock(
                TimetableBlockValues(startMinute: block.start, lengthMinutes: block.length, title: block.title),
                to: lane, on: schoolWeek, in: context, now: now
            ).count
        }
        return added
    }

    /// The weekly rows Settings › Schedules lists: our class's blocks, then
    /// the groups other teachers take the children to, each running on `day`
    /// or later.
    static func weeklyRows(
        in context: NSManagedObjectContext, names: [String: String], on day: Date,
        calendar: Calendar = AppCalendar.shared
    ) -> [WeeklyRow] {
        let lanes = TimetableService.lanes(in: context)
        let classLaneID = classLane(in: context)?.id?.uuidString.uppercased()
        let lanesByID = Dictionary(
            lanes.compactMap { lane in lane.id.map { ($0.uuidString.uppercased(), lane) } },
            uniquingKeysWith: { first, _ in first }
        )
        let today = calendar.startOfDay(for: day)
        let weekly = TimetableService.blocks(in: context).filter { block in
            guard block.onDay == nil, block.weekday != nil, block.lengthMinutes > 0 else { return false }
            if let until = block.validUntil, calendar.startOfDay(for: until) < today { return false }
            return true
        }
        var groups: [String: [CDTimetableBlock]] = [:]
        for block in weekly {
            let laneKey = block.laneID.uppercased()
            let isClass = laneKey == classLaneID && block.studentIDs.isEmpty && (block.teacherLaneID ?? "").isEmpty
            let isGroup = lanesByID[laneKey]?.isGuide == false && lanesByID[laneKey]?.kindRaw == "person"
                && !block.studentIDs.isEmpty
            guard isClass || isGroup else { continue }
            let key = [laneKey, block.title.trimmed().lowercased(), "\(block.startMinute)", "\(block.lengthMinutes)",
                       block.studentIDs.map { $0.uppercased() }.sorted().joined(separator: ",")]
                .joined(separator: "|")
            groups[key, default: []].append(block)
        }
        return groups.map { key, blocks in
            let first = blocks[0]
            let laneKey = first.laneID.uppercased()
            let isClass = laneKey == classLaneID
            let children = first.studentIDs.compactMap { names[$0.uppercased()] }.sorted()
            let teacher = lanesByID[laneKey]?.name.trimmed() ?? ""
            let who = isClass ? "Whole class" : ([children.joined(separator: ", "), teacher]
                .filter { !$0.isEmpty }.joined(separator: " · "))
            let weekdays = schoolWeekOrder(Set(blocks.compactMap(\.weekday)))
            return WeeklyRow(
                id: key, title: first.title.trimmed().isEmpty ? "A block" : first.title.trimmed(),
                start: Int(first.startMinute), end: Int(first.startMinute + first.lengthMinutes),
                weekdays: weekdays, who: who, isClassBlock: isClass, blockIDs: blocks.map(\.objectID)
            )
        }
        .sorted { lhs, rhs in
            if lhs.isClassBlock != rhs.isClassBlock { return lhs.isClassBlock }
            return (lhs.start, lhs.title) < (rhs.start, rhs.title)
        }
    }

    /// Weekdays Monday first.
    static func schoolWeekOrder(_ days: Set<Weekday>) -> [Weekday] {
        let order: [Weekday] = [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday]
        return order.filter(days.contains)
    }

    /// "Mon–Fri", "Mon, Wed", "Thu".
    static func daysText(_ weekdays: [Weekday]) -> String {
        if weekdays == schoolWeek { return "Mon–Fri" }
        return weekdays.map(\.shortName).joined(separator: ", ")
    }
}
