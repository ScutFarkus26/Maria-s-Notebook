// TodayRunningOrder.swift
// Meetings in the day's running order (plan "Today in two halves", Danny's
// answer of 2026-12-10: "meetings are what is next for me to do"). A booked
// meeting is a row among the lessons, in Morning or Afternoon, dragged like a
// lesson, and drawn as the Next card when it reaches the top.
//
// A meeting has no time (`MeetingScheduler` books it on the day's start), so
// its half can't come from the meeting. It comes from the day's saved order
// instead (`CDTodayAgendaOrder`, no new data): the order is saved with a
// marker row where the Afternoon heading sits, and a meeting saved after the
// marker is an afternoon meeting. The marker is known by its id, not its kind:
// an older build reads an unknown kind as a lesson and may write it back as
// one, but it keeps the id.
//
// A meeting with no saved place (just booked, or the day was saved before
// meetings joined the order) lands right after the lesson you're on: the
// first lesson not yet given. With none, it goes to the end of the half
// you're in now.

import Foundation

enum TodayRunningOrder {

    /// The id of the order row that stands for the Afternoon heading.
    static let afternoonMarkerID = UUID(uuidString: "A7E2A7E2-0000-4000-8000-0000000000AF") ?? UUID()

    /// The halves with the meetings in them, and whether any meeting had no
    /// saved place. The caller saves the order then, so a new meeting keeps
    /// the place it landed in: otherwise it would land again on each reload,
    /// after whichever lesson is open by then, and never reach the top.
    struct Placement<Item> {
        var halves: TodayDayHalves.Split<Item>
        var placedNew: Bool
    }

    /// `halves` with `meetings` placed among their items.
    ///
    /// - `savedIDs`: the day's saved order, first to last.
    /// - `isOpenLesson`: a lesson not yet given (the one a new meeting follows).
    /// - `nowHalf`: the half a new meeting joins when no lesson is open.
    static func place<Item: Identifiable>(
        meetings: [Item],
        into halves: TodayDayHalves.Split<Item>,
        savedIDs: [UUID],
        isOpenLesson: (Item) -> Bool,
        nowHalf: DayPeriod
    ) -> Placement<Item> where Item.ID == UUID {
        Placement(
            halves: placing(
                meetings: meetings, into: halves, savedIDs: savedIDs,
                isOpenLesson: isOpenLesson, nowHalf: nowHalf
            ),
            placedNew: hasUnsaved(meetings, savedIDs: savedIDs)
        )
    }

    /// Whether a meeting has no saved place: it isn't in the order, or the
    /// order has no marker yet.
    static func hasUnsaved<Item: Identifiable>(_ meetings: [Item], savedIDs: [UUID]) -> Bool where Item.ID == UUID {
        guard !meetings.isEmpty else { return false }
        let saved = Set(savedIDs)
        return !saved.contains(afternoonMarkerID) || meetings.contains { !saved.contains($0.id) }
    }

    private static func placing<Item: Identifiable>(
        meetings: [Item],
        into halves: TodayDayHalves.Split<Item>,
        savedIDs: [UUID],
        isOpenLesson: (Item) -> Bool,
        nowHalf: DayPeriod
    ) -> TodayDayHalves.Split<Item> where Item.ID == UUID {
        guard !meetings.isEmpty else { return halves }
        var rank: [UUID: Int] = [:]
        for (index, savedID) in savedIDs.enumerated() where rank[savedID] == nil { rank[savedID] = index }
        // Saved places count only once the order has its marker: before that,
        // meeting rows were the old Meetings section's, with no half.
        let marker = rank[afternoonMarkerID]

        var result = halves
        var unplaced: [Item] = []
        for meeting in meetings {
            guard let marker, let place = rank[meeting.id] else {
                unplaced.append(meeting)
                continue
            }
            let half: DayPeriod = place > marker ? .afternoon : .morning
            // Before the first row saved after it; unsaved rows count as after.
            let items = result[half]
            let index = items.firstIndex { item in (rank[item.id] ?? Int.max) > place } ?? items.count
            result[half].insert(meeting, at: index)
        }
        guard !unplaced.isEmpty else { return result }

        for half in DayPeriod.allCases {
            if let open = result[half].firstIndex(where: isOpenLesson) {
                result[half].insert(contentsOf: unplaced, at: open + 1)
                return result
            }
        }
        result[nowHalf].append(contentsOf: unplaced)
        return result
    }

    /// `halves` with `meetings` placed among their items by time (plan
    /// "Meetings at times", which replaces the saved places above for
    /// meetings): each timed meeting goes in the half its minute is in (noon
    /// divides them), before the first row there that starts later; one with
    /// no time today goes at the end of `nowHalf`. The lessons keep their order.
    static func placeByTime<Item>(
        meetings: [Item],
        into halves: TodayDayHalves.Split<Item>,
        minute: (Item) -> Int?,
        nowHalf: DayPeriod
    ) -> TodayDayHalves.Split<Item> {
        var result = halves
        let timed = meetings.compactMap { item in minute(item).map { (item: item, minute: $0) } }
            .enumerated()
            .sorted { ($0.element.minute, $0.offset) < ($1.element.minute, $1.offset) }
            .map(\.element)
        for meeting in timed {
            let half: DayPeriod = meeting.minute < ScheduleDayHalf.noon ? .morning : .afternoon
            let items = result[half]
            let index = items.firstIndex { (minute($0) ?? Int.min) > meeting.minute } ?? items.count
            result[half].insert(meeting.item, at: index)
        }
        result[nowHalf].append(contentsOf: meetings.filter { minute($0) == nil })
        return result
    }

    /// The order to save: the morning, the marker, the afternoon.
    static func savedEntries<Item>(
        _ halves: TodayDayHalves.Split<Item>, entry: (Item) -> (AgendaItemType, UUID)
    ) -> [(AgendaItemType, UUID)] {
        halves.morning.map(entry) + [(.afternoonStart, afternoonMarkerID)] + halves.afternoon.map(entry)
    }
}
