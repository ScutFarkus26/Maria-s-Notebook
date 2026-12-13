// TodayView+QuickNote.swift
// Given on Today's lesson rows (the one Given sheet, `GivenSheet`, whose
// note is a quick note), the end-of-day sweep (`LessonSweepSheet`), Not
// ready / Not today on a row with an Up next pick, and the quick note on a
// lesson already given — the Quick Note window on the Mac, a sheet on the
// iPad and iPhone.

import CoreData
import SwiftUI

extension TodayView {

    /// Given on a lesson row (the Next row's button, ⌘↩, or a menu): the
    /// Given sheet, for any planned lesson. `day` is the day to record it
    /// on (the sweep: the plan's own day); nil is today. A lesson already
    /// given (wrap-up's Add Work…) opens the sheet straight away: the lesson
    /// flow only finishes a plan not given yet.
    func openGiven(_ sl: CDLessonAssignment, on day: Date? = nil) {
        if sl.isPresented {
            activeSheet = .given(givenModel(for: sl, on: day))
        } else if let day, !AppCalendar.shared.isDateInToday(day) {
            activeSheet = .given(givenModel(for: sl, on: day))
        } else {
            lessonFlow = .finish(sl.objectID)
        }
    }

    /// A lesson row tapped: the lesson page, on its ready check.
    func openLessonPage(_ sl: CDLessonAssignment) {
        guard let lessonID = UUID(uuidString: sl.lessonID) else { return }
        let ids = sl.resolvedStudentIDs
        let names = Dictionary(
            ids.map { ($0.uuidString.uppercased(), displayNameForID($0)) }, uniquingKeysWith: { first, _ in first }
        )
        let when = sl.scheduledFor.map {
            AppCalendar.shared.isDateInToday($0) ? "Today" : $0.formatted(.dateTime.weekday(.wide))
        }
        openedLesson = TodayOpenedLesson(
            lesson: UpNextOpenedLesson(
                lessonID: lessonID, planID: sl.id, when: when, isToday: when == "Today",
                childNames: ids.map(displayNameForID).joined(separator: ", ")
            ),
            names: names
        )
    }

    /// Start on a lesson row (`LessonFlowHost`).
    func openStart(_ sl: CDLessonAssignment) {
        lessonFlow = .start(sl.objectID)
    }

    /// When the row's lesson was started, nil before Start.
    func startedAt(_ sl: CDLessonAssignment) -> Date? {
        LessonFlowStarts.started(sl, ledger: viewModel.upNext.ledger.withRecords(in: viewContext))
    }

    /// Undo Start on a row.
    func undoStart(_ sl: CDLessonAssignment) {
        LessonFlowStarts.set(
            nil, plan: sl, ledger: viewModel.upNext.ledger, context: viewContext, saveCoordinator: saveCoordinator
        )
        viewModel.reload()
    }

    /// The Given sheet's model for a planned lesson: Today's rows and the
    /// teaching view's Given both use it (plan "Lesson pages beside Today").
    func givenModel(for sl: CDLessonAssignment, on day: Date? = nil) -> UpNextGiven {
        viewModel.upNext.given(
            for: sl, name: { displayNameForID($0) }, checkFirst: viewModel.checkFirst(for: sl),
            earlierPractice: viewModel.earlierPractice(for: sl), on: day, context: viewContext
        )
    }

    /// "Before you go": every lesson not yet answered, today's and earlier.
    func openSweep() {
        activeSheet = .sweep
    }

    /// Given… on a sweep row: the Given sheet, set to the plan's own day.
    func openSweepGiven(_ row: LessonSweep.Row) {
        guard let plan = viewContext.existing(CDLessonAssignment.self, row.objectID), !plan.isDeleted else {
            activeSheet = .sweep
            return
        }
        activeSheet = .sweepGiven(viewModel.upNext.given(
            for: plan, name: { displayNameForID($0) }, checkFirst: viewModel.checkFirst(for: plan),
            earlierPractice: viewModel.earlierPractice(for: plan), on: row.day, context: viewContext
        ))
    }

    /// Not ready… or Not today… on a row with an Up next pick.
    func openTakeOff(_ card: UpNextTodayModel.Card, notReady: Bool) {
        activeSheet = .takeOff(UpNextTakeOff(card: card, notReady: notReady))
    }

    /// The quick note on the presentation with `id`.
    func openLessonQuickNote(for id: UUID) {
        #if os(macOS)
        LessonQuickNoteTarget.shared.open(id)
        openWindow(id: LessonQuickNote.windowID)
        #else
        activeSheet = .lessonQuickNote(presentationID: id)
        #endif
    }
}
