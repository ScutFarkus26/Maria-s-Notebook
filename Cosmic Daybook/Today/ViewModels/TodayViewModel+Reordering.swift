// TodayViewModel+Reordering.swift
// Dragging rows on Today: the lessons and the booked meetings share one order
// for the day (`TodayAgendaBuilder`, `TodayRunningOrder`), in two halves (plan
// "Today in two halves"): a drag within a half reorders it, and a drag across
// the halves moves the row to the other half.

import CoreData
import SwiftUI

extension TodayViewModel {

    /// The half an agenda item sits in (`TodayDayHalves.half`).
    func halfOf(_ item: AgendaItem, upNext: UpNextTodayModel) -> DayPeriod {
        guard case .lesson(let assignment) = item else { return .morning }
        let pickHalf = upNext.card(for: assignment).map { card -> DayPeriod in
            card.pick.half == .morning ? .morning : .afternoon
        }
        return TodayDayHalves.half(of: assignment, pickHalf: pickHalf)
    }

    /// The day's agenda of what is still to do, split by half: the lessons
    /// not yet given, with the booked meetings among them by time (plan
    /// "Meetings at times", `TodayMeetingTimes`). A lesson given or a meeting
    /// held today leaves the list; it shows under Also today › Todos and the
    /// rest › Done so far today, and in Wrap-up. Nothing is saved: a
    /// meeting's time is worked out on each reload, or set by Danny.
    func setAgenda(lessons: [CDLessonAssignment], day: Date) {
        let agenda = TodayAgendaBuilder.buildAgenda(lessons: lessons, day: day, context: context)
        let byHalf = TodayDayHalves.split(agenda) { [upNext] item in halfOf(item, upNext: upNext) }
        let times = TodayMeetingTimes.make(
            TodayMeetingTimes.Input(
                day: day, meetings: dayMeetings, lessons: lessons, list: upNext.lastRunningList, ledger: upNext.ledger
            ),
            in: context
        )
        meetingTimes = times
        let meetings = scheduledMeetings.map { AgendaItem.meeting($0) }
        var result = TodayRunningOrder.placeByTime(
            meetings: meetings, into: byHalf, minute: { times.minute(of: $0) },
            nowHalf: Self.nowHalf(on: day, morningOver: upNext.ledger.withRecords(in: context).morningOver(on: day))
        )
        // A lesson with a set time leads its half; meetings stay by time.
        for half in DayPeriod.allCases where !result[half].contains(where: Self.isMeetingRow) {
            result[half] = TodayAgendaBuilder.leadingWithSetTimes(result[half])
        }
        // After a drop, only the agenda glides; the rest of the reload doesn't.
        let animates = animatesNextAgenda
        animatesNextAgenda = false
        withAnimation(animates ? Self.dropAnimation : nil) {
            halves = result
            agendaItems = result.all
        }
    }

    /// The half an untimed meeting goes at the end of: the half it is now
    /// on today (the afternoon once Done for the Morning), else the morning.
    static func nowHalf(on day: Date, morningOver: Bool, now: Date = Date()) -> DayPeriod {
        guard AppCalendar.shared.isDateInToday(day) else { return .morning }
        return morningOver ? .afternoon : DayPeriod(scheduledFor: now)
    }

    static func isMeetingRow(_ item: AgendaItem) -> Bool {
        switch item {
        case .meeting, .metMeeting: true
        default: false
        }
    }

    /// The meetings in the running order, first to last.
    var meetingsInOrder: [CDScheduledMeeting] {
        agendaItems.compactMap { item in
            if case .meeting(let meeting) = item { return meeting }
            return nil
        }
    }

    /// A drag in the Lessons list, whose rows are `TodayDayHalves.rows(halves)`
    /// (two heading rows among the lessons and meetings). A lesson dropped in
    /// the other half moves there: its calendar slot changes half
    /// (`DayPeriod.applied`), as the planning screens' AM/PM does. A meeting
    /// dropped anywhere is pinned at the time of the slot it lands in
    /// (`pinMeeting`). Lessons with a set time, given ones and meetings
    /// already held can't be picked up.
    func moveLessonRow(from source: IndexSet, to destination: Int) {
        let rows = TodayDayHalves.rows(halves)
        if let index = source.first, source.count == 1, rows.indices.contains(index),
           case .item(.meeting(let meeting)) = rows[index] {
            let moved = TodayDayHalves.moving(halves, fromOffsets: source, toOffset: destination)
            if let minute = Self.slotMinute(for: meeting, in: moved, times: meetingTimes) {
                // The reload in `pinMeeting` places it by its new time; the
                // rows glide there rather than snap (`animatesNextAgenda`).
                animatesNextAgenda = true
                pinMeeting(meeting, at: minute)
            }
            return
        }
        let moved = TodayDayHalves.moving(halves, fromOffsets: source, toOffset: destination)
        var result = TodayDayHalves.Split<AgendaItem>()
        for half in DayPeriod.allCases {
            for item in moved[half] {
                if case .lesson(let assignment) = item, !assignment.isPresented,
                   let scheduled = assignment.scheduledFor,
                   DayPeriod(scheduledFor: scheduled) != half {
                    assignment.scheduledFor = half.applied(to: scheduled)
                    assignment.modifiedAt = Date()
                }
            }
            result[half] = moved[half].contains(where: Self.isMeetingRow)
                ? moved[half] : TodayAgendaBuilder.leadingWithSetTimes(moved[half])
        }
        // Animated so the other rows glide to their new places after a drop
        // instead of jumping there. The save below is unchanged. The reload
        // its save brings later rebuilds the order, placing meetings by time;
        // if that moves a row (a lesson dragged past a meeting), it glides
        // there too (`animatesNextAgenda`).
        animatesNextAgenda = true
        withAnimation(Self.dropAnimation) {
            halves = result
            agendaItems = result.all
        }
        // One save for the lessons' order and any lesson's half. Meetings are
        // placed by time, so the order saved leaves the held ones out.
        var saved = result
        for half in DayPeriod.allCases {
            saved[half] = result[half].filter { if case .metMeeting = $0 { false } else { true } }
        }
        TodayAgendaBuilder.saveOrder(halves: saved, day: date, context: context)
    }

    /// The time of the slot a meeting was dropped in: right after the row
    /// above it ends, else 10 minutes before the row below it starts, else
    /// the start of its half.
    static func slotMinute(
        for meeting: CDScheduledMeeting, in halves: TodayDayHalves.Split<AgendaItem>, times: TodayMeetingTimes
    ) -> Int? {
        for half in DayPeriod.allCases {
            let items = halves[half]
            guard let index = items.firstIndex(where: { $0.id == meeting.id }) else { continue }
            if let above = items[..<index].reversed().lazy.compactMap({ times.end(of: $0) }).first {
                return above
            }
            if let below = items[(index + 1)...].lazy.compactMap({ times.minute(of: $0) }).first {
                return max(below - MeetingPlacement.length, half == .morning ? times.dayStart : ScheduleDayHalf.noon)
            }
            return half == .morning ? times.dayStart : ScheduleDayHalf.noon
        }
        return nil
    }

    /// How rows settle after a drop in the Lessons list.
    static let dropAnimation: Animation = .smooth(duration: 0.3)

    /// Pins a meeting at `minute` on its day and saves.
    func pinMeeting(_ meeting: CDScheduledMeeting, at minute: Int?) {
        meeting.setTime(minute: minute)
        context.safeSave()
        reload()
    }
}
