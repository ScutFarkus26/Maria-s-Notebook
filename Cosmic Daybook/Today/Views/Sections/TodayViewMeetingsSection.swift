// TodayViewMeetingsSection.swift
// The row a booked meeting has among the lessons at its time
// (`TodayMeetingRow`, plan "Meetings at times"), and the supporting functions
// (start, done, move, Not Today; lesson plan resolution). Today's "Due for a
// meeting" list was taken out on 2026-12-14: Up next books the children due.

import SwiftUI
import CoreData
import OSLog

extension TodayView {

    /// A booked meeting's row among the lessons, at its time (plan "Meetings
    /// at times"). As the Next row it carries Meet now (⌘↩).
    func meetingRow(_ meeting: CDScheduledMeeting, isNext: Bool) -> some View {
        TodayMeetingRow(
            model: meetingRowModel(meeting),
            isNext: isNext,
            shortcut: isNext ? nextCardShortcut : nil,
            actions: meetingRowActions(meeting)
        )
    }

    /// A meeting held today, dimmed where it happened.
    func metMeetingRow(_ met: CDStudentMeeting) -> some View {
        TodayMetMeetingRow(
            names: completedMeetingStudentName(for: met),
            minute: viewModel.meetingTimes.minute(of: .metMeeting(met))
        )
    }

    /// A meeting with no place on the day, or a pinned time already passed:
    /// it isn't drawn as the Next card.
    func isPassedOrUnplaced(_ meeting: CDScheduledMeeting) -> Bool {
        switch meetingTimeState(meeting) {
        case .noRoom, .nextDay, .away, .passed: true
        default: false
        }
    }

    func meetingTimeState(_ meeting: CDScheduledMeeting) -> TodayMeetingRow.TimeState {
        let times = viewModel.meetingTimes
        guard let id = meeting.id, let placed = times.placed[id] else {
            return meeting.setMinute != nil ? .pinned : .noRoom
        }
        if placed.how == .pinned, let start = placed.start, AppCalendar.shared.isDateInToday(viewModel.date),
           let now = MeetingTime.nowMinute(on: viewModel.date), start + MeetingPlacement.length <= now {
            return .passed(next: times.nextFree[id])
        }
        switch placed.how {
        case .pinned: return .pinned
        case .held: return .held
        case .gap: return .placed
        case .noRoom: return .noRoom
        case .nextDay: return .nextDay
        case .away: return .away
        }
    }

    private func meetingRowModel(_ meeting: CDScheduledMeeting) -> TodayMeetingRow.Model {
        let children = meetingChildren(for: meeting)
        let status = children.count == 1 ? children.first.flatMap { viewModel.meetingTimes.statuses[$0.id] } : nil
        var rhythm = ""
        if let status, status.isDue {
            let line = MeetingRhythmText.dueLine(status)
            rhythm = line.isEmpty ? "due for a meeting" : "due · " + line
        }
        return TodayMeetingRow.Model(
            names: meetingStudentName(for: meeting),
            children: children,
            minute: viewModel.meetingTimes.minute(of: meeting),
            state: meetingTimeState(meeting),
            rhythmLine: rhythm,
            lastMet: status.map(MeetingRhythmText.met) ?? "",
            purpose: meeting.purpose
        )
    }

    private func meetingRowActions(_ meeting: CDScheduledMeeting) -> TodayMeetingRow.Actions {
        TodayMeetingRow.Actions(
            meetNow: { startMeeting(meeting, with: $0) },
            done: { markMet($0) },
            openPage: { openStudentPage($0) },
            changeTime: { openChangeMeeting(meeting) },
            letTodayPlace: { viewModel.pinMeeting(meeting, at: nil) },
            moveDay: { openChangeMeeting(meeting) },
            notToday: { notToday(meeting) },
            pin: { viewModel.pinMeeting(meeting, at: $0) },
            tomorrow: { moveMeetingToNextDay(meeting) },
            later: laterAction(meeting)
        )
    }

    /// Swipe's Later: the next free time after the one it has today.
    private func laterAction(_ meeting: CDScheduledMeeting) -> (() -> Void)? {
        guard AppCalendar.shared.isDateInToday(viewModel.date), let id = meeting.id,
              let child = meetingChildren(for: meeting).first?.id else { return nil }
        let after = max(viewModel.meetingTimes.minute(of: meeting) ?? 0, MeetingTime.nowMinute(on: Date()) ?? 0)
        return {
            let free = TodayMeetingTimes.freeStarts(
                for: child, on: viewModel.date, list: viewModel.upNext.lastRunningList,
                ledger: viewModel.upNext.ledger, in: viewContext
            )
            if let next = viewModel.meetingTimes.nextFree[id] ?? free.first(where: { $0 > after }) {
                viewModel.pinMeeting(meeting, at: next)
                toast("Meeting moved to \(MeetingTime.words(next))")
            } else {
                toast("No free time later today")
            }
        }
    }

    // MARK: - Helpers

    func meetingStudentName(for meeting: CDScheduledMeeting) -> String {
        TodayMeetingRows.names(
            for: meeting.allStudentIDs.compactMap { UUID(uuidString: $0) },
            knownStudents: viewModel.meetingStudentsByID
        )
    }

    /// The children booked into the meeting, by short name, for the pick a
    /// group booking shows. A child no longer in the notebook is left out;
    /// when nobody is left, the first one opens (the session says she's gone).
    func meetingChildren(for meeting: CDScheduledMeeting) -> [TodayMeetingRow.Child] {
        let ids = meeting.allStudentIDs.compactMap { UUID(uuidString: $0) }
        let known = ids.compactMap { id in
            viewModel.meetingStudentsByID[id].map { TodayMeetingRow.Child(id: id, name: $0.shortName) }
        }
        if known.isEmpty, let first = ids.first {
            return [TodayMeetingRow.Child(id: first, name: "")]
        }
        return known
    }

    /// Opens the meeting with one child. Completing it takes only her off a
    /// group booking (`MeetingScheduler.clearMeeting(id:completedFor:)`).
    func startMeeting(_ meeting: CDScheduledMeeting, with studentID: UUID) {
        guard let meetingID = meeting.id else { return }
        selectedMeetingStudentID = studentID
        selectedMeetingID = meetingID
    }

    func clearScheduledMeeting(_ meeting: CDScheduledMeeting) {
        guard let meetingID = meeting.id else { return }
        MeetingScheduler.clearMeeting(id: meetingID, context: viewContext)
        viewModel.reload()
    }

    /// Done with no notes: she's met now (`MeetingQuickDone`).
    func markMet(_ studentID: UUID) {
        if MeetingQuickDone.markMet(studentID: studentID, context: viewContext) {
            viewModel.reload()
            toast("Met")
        } else {
            dependencies.toastService.showError("Couldn't mark the meeting done. Try again.")
        }
    }

    /// Not Today: today's booking goes; she stays due, so Up next books her
    /// again on the next school day. (To stop her meetings, her rhythm is Off
    /// on her page.)
    func notToday(_ meeting: CDScheduledMeeting) {
        clearScheduledMeeting(meeting)
        toast("Not today: Up next books her again next school day")
    }

    /// Tomorrow: the booking moves to the next school day, its time cleared.
    func moveMeetingToNextDay(_ meeting: CDScheduledMeeting) {
        guard let day = bumpTargetDay() else { return }
        meeting.date = MeetingTime.date(day: day, minute: nil)
        if saveCoordinator.save(viewContext, reason: "Move meeting to the next day") {
            viewModel.reload()
            toast("Moved to \(bumpTargetName)")
        }
    }

    func openChangeMeeting(_ meeting: CDScheduledMeeting) {
        guard let id = meeting.id else { return }
        activeSheet = .changeMeeting(id: id)
    }

    func openStudentPage(_ studentID: UUID) {
        appRouter.requestOpenStudentDetail(studentID)
    }

    func lessonForPresentation(_ presentation: CDLessonAssignment) -> CDLesson? {
        viewModel.lessonsByID[presentation.resolvedLessonID]
    }

    /// Opens the lesson's pages (`LessonPlanDocument`: the starred file, the
    /// newest remade album pages, else the first PDF). Access to a bookmarked
    /// file isn't started here: `LessonPlanDocument.open(fileAt:)` holds it
    /// while the file is open (review of the 2026-10-17 fixes, a2 #7).
    func openLessonPlan(for presentation: CDLessonAssignment) {
        guard let lesson = lessonForPresentation(presentation) else { return }
        LessonPlanDocument.open(for: lesson)
    }
}
