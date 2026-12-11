// TodayDayHalves.swift
// Today's lessons in two halves, Morning and Afternoon (plan "Today in two
// halves", step 2).
//
// Which half a lesson is in comes from what is already stored, nothing new:
//
//   1. a set time decides it (before noon is Morning);
//   2. else the half its calendar slot is in (`DayPeriod(scheduledFor:)`),
//      which is where Up next writes its pick (`UpNextWriter`) and what a drag
//      across the halves writes (`DayPeriod.applied(to:)`);
//   3. a lesson already given has no date any more (`markPresented` clears
//      it), so Up next's pick half, else the half of the time it was given;
//   4. else Morning.
//
// Reading the pick before the slot would make a dragged lesson snap back, so
// the slot wins; on every lesson Up next placed the two agree.
//
// Both halves are one list on screen with a heading row for each, because a
// SwiftUI List can't drag a row from one `ForEach` to another. `moving`
// turns a drag in that one list back into the two halves.

import CoreData
import Foundation
import SwiftUI

enum TodayDayHalves {

    // MARK: - Which half

    /// The half a lesson sits in, from plain values (the rules in the header).
    static func half(
        setMinute: Int?,
        scheduledFor: Date?,
        isGiven: Bool,
        pickHalf: DayPeriod?,
        presentedAt: Date?,
        calendar: Calendar = AppCalendar.shared
    ) -> DayPeriod {
        if let setMinute { return setMinute < ScheduleDayHalf.noon ? .morning : .afternoon }
        if let scheduledFor { return DayPeriod(scheduledFor: scheduledFor, using: calendar) }
        if isGiven {
            if let pickHalf { return pickHalf }
            if let presentedAt { return DayPeriod(scheduledFor: presentedAt, using: calendar) }
        }
        return pickHalf ?? .morning
    }

    /// The half a lesson on Today sits in. `pickHalf` is Up next's half for
    /// it, when Up next picked it today.
    static func half(
        of assignment: CDLessonAssignment,
        pickHalf: DayPeriod?,
        calendar: Calendar = AppCalendar.shared
    ) -> DayPeriod {
        let given = assignment.isPresented
        return half(
            setMinute: given ? nil : assignment.setTimeMinute(using: calendar),
            scheduledFor: given ? nil : assignment.scheduledFor,
            isGiven: given,
            pickHalf: pickHalf,
            presentedAt: assignment.presentedAt,
            calendar: calendar
        )
    }

    // MARK: - The two halves

    /// The day's items, by half, each half in the order given.
    struct Split<Item> {
        var morning: [Item] = []
        var afternoon: [Item] = []

        subscript(_ half: DayPeriod) -> [Item] {
            get { half == .morning ? morning : afternoon }
            set { if half == .morning { morning = newValue } else { afternoon = newValue } }
        }

        /// Morning, then Afternoon.
        var all: [Item] { morning + afternoon }
    }

    /// `items` split by `half`, keeping their order within each half.
    static func split<Item>(_ items: [Item], half: (Item) -> DayPeriod) -> Split<Item> {
        var result = Split<Item>()
        for item in items { result[half(item)].append(item) }
        return result
    }

    // MARK: - One list on screen

    /// A row of the one list: a half's heading, or an item.
    enum Row<Item> {
        case heading(DayPeriod)
        case item(Item)
    }

    /// The list on screen: the Morning heading, the morning, the Afternoon
    /// heading, the afternoon.
    static func rows<Item>(_ split: Split<Item>) -> [Row<Item>] {
        [.heading(.morning)] + split.morning.map { .item($0) }
            + [.heading(.afternoon)] + split.afternoon.map { .item($0) }
    }

    /// The halves after a drag in the list from `rows`. The headings can't be
    /// picked up; a row dropped above the Morning heading is a morning row,
    /// and one below the Afternoon heading an afternoon row.
    static func moving<Item>(
        _ split: Split<Item>, fromOffsets source: IndexSet, toOffset destination: Int
    ) -> Split<Item> {
        var list = rows(split)
        list.move(fromOffsets: source, toOffset: destination)
        var result = Split<Item>()
        var current = DayPeriod.morning
        for row in list {
            switch row {
            case .heading(let half): if half == .afternoon { current = .afternoon }
            case .item(let item): result[current].append(item)
            }
        }
        return result
    }

    // MARK: - Words

    /// "5 lessons", "1 lesson", "2 lessons, 1 meeting", "1 meeting",
    /// "Nothing planned".
    static func countLine(_ count: Int, meetings: Int = 0) -> String {
        var parts: [String] = []
        if count > 0 { parts.append(UpNextWords.count(count, "lesson", "lessons")) }
        if meetings > 0 { parts.append(UpNextWords.count(meetings, "meeting", "meetings")) }
        return parts.isEmpty ? "Nothing planned" : parts.joined(separator: ", ")
    }
}
