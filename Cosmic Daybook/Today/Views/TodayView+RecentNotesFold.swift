// TodayView+RecentNotesFold.swift
// Recent observations are private (Danny, 2026-12-13): the list starts
// folded every time Today is opened, folds when the app goes to the
// background, and folds itself after a minute with no activity on Today.
// Activity is a tap or click anywhere on Today, a scroll of its lists, or
// the header itself. One sleeping task while the list is open; nothing runs
// while it is folded.

import SwiftUI

extension TodayView {

    /// How long Today can sit untouched before the observations fold.
    static let recentNotesIdleLimit: TimeInterval = 60

    /// Restarts the minute. Cheap: the body never reads the time.
    func noteRecentNotesActivity() {
        if isRecentNotesOpen { recentNotesLastActivity = Date.now }
    }

    func foldsRecentNotesWhenIdle(_ content: some View) -> some View {
        content
            .simultaneousGesture(TapGesture().onEnded { noteRecentNotesActivity() })
            .task(id: isRecentNotesOpen) { await foldRecentNotesWhenIdle() }
            .onDisappear { isRecentNotesOpen = false }
    }

    /// Sleeps until a minute has passed since the last activity, then folds.
    /// Cancelled when the list folds by hand or Today goes away.
    private func foldRecentNotesWhenIdle() async {
        guard isRecentNotesOpen else { return }
        recentNotesLastActivity = Date.now
        while true {
            let left = Self.recentNotesIdleLimit - Date.now.timeIntervalSince(recentNotesLastActivity)
            if left <= 0 {
                adaptiveWithAnimation(.snappy(duration: 0.2)) { isRecentNotesOpen = false }
                return
            }
            do { try await Task.sleep(for: .seconds(left)) } catch { return }
        }
    }
}
