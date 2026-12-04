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
    case classGrid(ClassGridViewKind)
    /// Today with the This week sheet open, on the Parsha year map when asked.
    case thisWeek(opensYearMap: Bool)
}
