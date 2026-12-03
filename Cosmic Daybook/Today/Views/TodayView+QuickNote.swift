// TodayView+QuickNote.swift
// Given on Today's lesson rows (the record sheet, `UpNextRecordSheet`, whose
// note is a quick note), Not ready / Not today on a row with an Up next pick,
// and the quick note on a lesson already given — the Quick Note window on
// the Mac, a sheet on the iPad and iPhone.

import SwiftUI

extension TodayView {

    /// Given on a lesson row (the Next row's button, ⌘↩, or a menu): the
    /// record sheet, for any planned lesson.
    func openGiven(_ sl: CDLessonAssignment) {
        activeSheet = .given(viewModel.upNext.given(
            for: sl, name: { displayNameForID($0) }, checkFirst: viewModel.checkFirst(for: sl), context: viewContext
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
