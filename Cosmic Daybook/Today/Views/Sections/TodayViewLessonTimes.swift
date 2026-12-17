// TodayViewLessonTimes.swift
// When the lessons on Today happen (Danny's Today at 1:21 PM, 2026-12-16):
// a lesson whose time has gone by (its time with the other class ended, its
// set time run, or the morning over) isn't the Next card and carries a
// "Time passed" line with the moves for it; an untimed lesson shows where
// Up next's running list expects it to start ("~2:10"), or "No room today".
// The rules are `TodayLessonTimes`; the times are `TodayMeetingTimes`.

import SwiftUI

extension TodayView {

    /// Today's day as Up next's running list timed it, when it reaches it.
    private var shownDayTiming: UpNextTimingDay? {
        viewModel.upNext.lastRunningList.days.first { AppCalendar.shared.isDate($0.day, inSameDayAs: viewModel.date) }
    }

    /// Whether the lesson's time on today has gone by (`TodayLessonTimes.isPassed`).
    func isTimePassed(_ sl: CDLessonAssignment) -> Bool {
        guard !sl.isPresented, let now = MeetingTime.nowMinute(on: viewModel.date) else { return false }
        let ledger = viewModel.upNext.ledger
        let lesson = TodayLessonTimes.Lesson(
            half: viewModel.halfOf(.lesson(sl), upNext: viewModel.upNext),
            setMinute: sl.setTimeMinute(),
            length: ledger.lessonLengths[sl.resolvedLessonID.uuidString.uppercased()] ?? ledger.standardLength,
            blockEnd: mergedClassBlock(for: .lesson(sl))?.end,
            isStarted: startedAt(sl) != nil
        )
        let morningEnds = TodayLessonTimes.morningEnds(classBlocks: shownDayTiming?.classBlocks ?? [])
        return TodayLessonTimes.isPassed(lesson, now: now, morningEnds: morningEnds)
    }

    /// What an untimed lesson's time column says, or nil.
    func lessonColumn(_ sl: CDLessonAssignment, pickHalf: UpNextHalf?, isPassed: Bool) -> TodayLessonTimes.Column? {
        guard !sl.isPresented, let id = sl.id else { return nil }
        let times = viewModel.meetingTimes
        return TodayLessonTimes.column(
            estimate: times.timesLessons ? times.lessonSpans[id]?.lowerBound : nil,
            noRoom: times.lessonsNoRoom.contains(id),
            movedOff: times.lessonsMovedOff[id] != nil,
            isPassed: isPassed,
            pickHalf: pickHalf.map { $0 == .morning ? .morning : .afternoon }
        )
    }

    /// The line under a lesson whose time has passed or that has no room
    /// today, with its moves; nil for any other.
    func lessonTimeBand(_ sl: CDLessonAssignment, isPassed: Bool) -> LessonRowBand? {
        guard !sl.isPresented else { return nil }
        let tomorrow = LessonRowAction(title: bumpTargetTitle, systemImage: "calendar.badge.plus") {
            bumpLessonToTomorrow(sl)
        }
        if isPassed {
            var buttons: [LessonRowAction] = []
            if mergedClassBlock(for: .lesson(sl)) != nil {
                if let next = TodayLessonTimes.nextOtherClassTime(
                    after: viewModel.date, in: viewModel.upNext.lastRunningList.days, calendar: calendar
                ) {
                    let name = next.day.formatted(.dateTime.weekday(.wide))
                    buttons.append(LessonRowAction(
                        title: "Move to \(name) \(MeetingTime.words(next.minute))", systemImage: "calendar"
                    ) {
                        moveLesson(sl, to: next.day, name: name)
                    })
                }
            } else if afternoonTimeRemains(for: sl) {
                buttons.append(LessonRowAction(title: "This Afternoon", systemImage: "sun.max") {
                    moveLessonToAfternoon(sl)
                })
            }
            buttons.append(tomorrow)
            return LessonRowBand(text: "Time passed", systemImage: "clock.badge.exclamationmark", buttons: buttons)
        }
        guard let id = sl.id else { return nil }
        if viewModel.meetingTimes.lessonsNoRoom.contains(id) {
            return LessonRowBand(
                text: "No room before clean-up", systemImage: "clock.badge.xmark", warns: false, buttons: [tomorrow]
            )
        }
        if let line = viewModel.meetingTimes.lessonsMovedOff[id] {
            return LessonRowBand(text: line, systemImage: "arrow.turn.down.right", warns: false, buttons: [tomorrow])
        }
        return nil
    }

    /// A morning lesson can still go this afternoon: it is today, now is
    /// before clean-up less its length, and it isn't in the afternoon already.
    private func afternoonTimeRemains(for sl: CDLessonAssignment) -> Bool {
        guard let now = MeetingTime.nowMinute(on: viewModel.date), let day = shownDayTiming,
              viewModel.halfOf(.lesson(sl), upNext: viewModel.upNext) == .morning else { return false }
        let ledger = viewModel.upNext.ledger
        let length = ledger.lessonLengths[sl.resolvedLessonID.uuidString.uppercased()] ?? ledger.standardLength
        return now + length <= day.cleanUp
    }

    /// Moves a lesson to the start of this afternoon's half, as Later's
    /// This Afternoon does (`LessonFlowLater`).
    func moveLessonToAfternoon(_ sl: CDLessonAssignment) {
        LessonFlowLater.thisAfternoon.apply(to: sl, today: viewModel.date, context: viewContext)
        if saveCoordinator.save(viewContext, reason: "Move lesson to this afternoon") {
            viewModel.reload()
            toast("Moved to this afternoon")
        }
    }

    /// Moves a lesson to `day`, keeping a set time it has (its next time
    /// with the other class: the block takes it whatever its place).
    func moveLesson(_ sl: CDLessonAssignment, to day: Date, name: String) {
        sl.schedule(onDay: day, keepingTimeUsing: AppCalendar.shared)
        if saveCoordinator.save(viewContext, reason: "Move lesson to the next time with the other class") {
            viewModel.reload()
            toast("Moved to \(name)")
        }
    }
}
