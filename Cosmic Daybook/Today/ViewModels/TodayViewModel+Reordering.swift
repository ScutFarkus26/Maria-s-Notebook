// TodayViewModel+Reordering.swift
// Dragging rows on Today: the Lessons agenda and the Meetings section each keep
// their own order for the day (`TodayAgendaBuilder`). The lessons are in two
// halves (plan "Today in two halves"): a drag within a half reorders it, and a
// drag across the halves moves the lesson to the other half.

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

    /// The day's agenda, given lessons in their places, greyed (plan "Today
    /// in two halves"), split by half.
    func setAgenda(lessons: [CDLessonAssignment], day: Date) {
        let agenda = TodayAgendaBuilder.buildAgenda(lessons: lessons, day: day, context: context, includingGiven: true)
        halves = TodayDayHalves.split(agenda) { [upNext] item in halfOf(item, upNext: upNext) }
        agendaItems = halves.all
    }

    /// Moves agenda items and persists the new order. Lessons with a set time
    /// stay first, in clock order (`TodayAgendaBuilder.moving`).
    func moveAgendaItem(from source: IndexSet, to destination: Int) {
        agendaItems = TodayAgendaBuilder.moving(agendaItems, fromOffsets: source, toOffset: destination)
        TodayAgendaBuilder.saveOrder(items: agendaItems, day: date, context: context)
    }

    /// A drag in the Lessons list, whose rows are `TodayDayHalves.rows(halves)`
    /// (two heading rows among the lessons). A lesson dropped in the other
    /// half moves there: its calendar slot changes half (`DayPeriod.applied`),
    /// as the planning screens' AM/PM does. Lessons with a set time, and
    /// given ones, can't be picked up.
    func moveLessonRow(from source: IndexSet, to destination: Int) {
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
            result[half] = TodayAgendaBuilder.leadingWithSetTimes(moved[half])
        }
        halves = result
        agendaItems = result.all
        // One save for the order and any half that changed.
        TodayAgendaBuilder.saveOrder(items: agendaItems, day: date, context: context)
    }

    /// Moves scheduled meetings and persists the new order.
    func moveMeeting(from source: IndexSet, to destination: Int) {
        scheduledMeetings.move(fromOffsets: source, toOffset: destination)
        TodayAgendaBuilder.saveMeetingOrder(
            meetingIDs: scheduledMeetings.compactMap(\.id), day: date, context: context
        )
    }
}
