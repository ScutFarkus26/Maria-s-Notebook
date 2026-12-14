// ScreenLanding.swift
// Where a retired sidebar row opens inside the screen that took its place.

import Foundation

/// The view a retired destination lands on (Simplify the app, Phase 11).
/// Three-Year View and Progress Dashboard became views of the Class Grid
/// (Lesson Recall did too, until Recall was taken out on 2026-11-21); Stories and Procedures were
/// types in Resources until it was taken out on 2026-11-22; This Week's Parsha and Parsha Calendar
/// became Today's This week sheet and its year map (2026-12-04). A saved scene or a router jump to one
/// of them sets `AppRouter.screenLanding`, and the screen takes it once.
nonisolated enum ScreenLanding: Hashable, Sendable {
    /// Today with the This week sheet open, on the Parsha year map when asked.
    case thisWeek(opensYearMap: Bool)
    /// Students › Whole class on a tab, or on the tab it last showed (nil).
    case wholeClass(WholeClassTab?)
    /// Settings on one category (Calendar and Schedules left the sidebar,
    /// 2026-12-12).
    case settings(SettingsLanding)
    /// Today with its attendance sheet open: a full-size iPad has no
    /// Attendance row, so Open Attendance and the roll's reminder land here.
    case attendanceSheet
}

/// The Whole class page's two tabs (slim sidebar, 2026-12-12).
nonisolated enum WholeClassTab: String, CaseIterable, Identifiable, Hashable, Sendable {
    case notes
    case record

    var id: String { rawValue }

    var title: String {
        switch self {
        case .notes: "Notes"
        case .record: "Record"
        }
    }
}

/// The Settings categories a retired row lands on, by `SettingsCategory` raw
/// value; a Why line that names a special case lands on Up next.
nonisolated enum SettingsLanding: String, Hashable, Sendable {
    case schoolCalendar
    case schedules
    case upNext
}
