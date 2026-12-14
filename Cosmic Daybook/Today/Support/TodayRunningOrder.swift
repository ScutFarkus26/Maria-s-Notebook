// TodayRunningOrder.swift
// Meetings in the day's running order (plan "Today in two halves", Danny's
// answer of 2026-12-10: "meetings are what is next for me to do"). A booked
// meeting is a row among the lessons, in Morning or Afternoon, dragged like a
// lesson, and drawn as the Next card when it reaches the top.
//
// Since plan "Meetings at times" a meeting goes in by its time
// (`placeByTime`). The day's order is still saved with a marker row where the
// Afternoon heading sits (`CDTodayAgendaOrder`); the marker is known by its
// id, not its kind: an older build reads an unknown kind as a lesson and may
// write it back as one, but it keeps the id.

import Foundation

enum TodayRunningOrder {

    /// The id of the order row that stands for the Afternoon heading.
    static let afternoonMarkerID = UUID(uuidString: "A7E2A7E2-0000-4000-8000-0000000000AF") ?? UUID()

    /// `halves` with `meetings` placed among their items by time (plan
    /// "Meetings at times", which replaced the meetings' saved places): each timed meeting goes in the half its minute is in (noon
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
