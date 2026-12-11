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

    /// The day's agenda, given lessons in their places, greyed (plan "Today
    /// in two halves"), split by half, with the booked meetings among the
    /// lessons (`TodayRunningOrder`). A meeting with no saved place yet is
    /// saved where it landed, once.
    func setAgenda(lessons: [CDLessonAssignment], day: Date) {
        let agenda = TodayAgendaBuilder.buildAgenda(lessons: lessons, day: day, context: context, includingGiven: true)
        let byHalf = TodayDayHalves.split(agenda) { [upNext] item in halfOf(item, upNext: upNext) }
        let placement = TodayRunningOrder.place(
            meetings: scheduledMeetings.map { AgendaItem.meeting($0) },
            into: byHalf,
            savedIDs: TodayAgendaBuilder.savedOrderIDs(for: day, context: context),
            isOpenLesson: { item in
                if case .lesson(let assignment) = item { return !assignment.isPresented }
                return false
            },
            nowHalf: DayPeriod(scheduledFor: Date())
        )
        var result = placement.halves
        // A saved place can put a meeting above a lesson with a set time.
        for half in DayPeriod.allCases {
            result[half] = TodayAgendaBuilder.leadingWithSetTimes(result[half])
        }
        halves = result
        agendaItems = result.all
        if placement.placedNew {
            TodayAgendaBuilder.saveOrder(halves: result, day: day, context: context)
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
    /// (`DayPeriod.applied`), as the planning screens' AM/PM does; a meeting's
    /// half is its place in the saved order. Lessons with a set time, and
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
        // One save for the order, the meetings' halves and any lesson's half.
        TodayAgendaBuilder.saveOrder(halves: result, day: date, context: context)
    }
}
