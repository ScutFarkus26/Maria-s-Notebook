//
//  UpNextSpecialCaseLink.swift
//  Cosmic Daybook
//
//  A Why line that names a special case opens it (plan "Up next in three
//  layers", step 6): Settings › Up next, scrolled to that special case's
//  row, which is outlined for a moment. The row to show waits in this
//  device's defaults until the Special cases list appears (or, already on
//  screen, sees it change) and takes it; one not taken within a minute is
//  let go, so an old tap never outlines a row days later.
//

import Foundation

enum UpNextSpecialCaseLink {
    /// The special case waiting to be shown (its id), on this device only.
    static let pendingKey = "settings.upNext.openSpecialCase"
    /// When it was asked for (seconds since 1970), on this device only.
    static let pendingAtKey = "settings.upNext.openSpecialCaseAt"
    /// How long a request waits for the list to take it.
    static let freshFor: TimeInterval = 60

    /// The scroll target of a special case's row.
    static func anchor(_ id: String) -> String { "upNext.specialCase.\(id)" }

    /// The special case to show: `id` when there is one and it was asked
    /// for within the last minute (`askedAt`, seconds since 1970).
    static func request(_ id: String, askedAt: Double, now: Date = Date()) -> String? {
        guard !id.isEmpty else { return nil }
        let age = now.timeIntervalSince1970 - askedAt
        return (0...freshFor).contains(age) ? id : nil
    }

    /// Opens Settings › Up next on the special case `id`: the Settings
    /// window on the Mac (`openSettingsWindow`), the Settings page elsewhere,
    /// where the landing pushes the Up next pane on a narrow screen.
    @MainActor
    static func open(_ id: String, router: AppRouter, openSettingsWindow: () -> Void) {
        let defaults = UserDefaults.standard
        // The time first: the list takes the id the moment it changes.
        defaults.set(Date().timeIntervalSince1970, forKey: pendingAtKey)
        defaults.set(id, forKey: pendingKey)
        defaults.set(SettingsCategory.upNext.rawValue, forKey: UserDefaultsKeys.settingsSelectedCategory)
        #if os(macOS)
        openSettingsWindow()
        #else
        router.screenLanding = .settings(.upNext)
        router.navigateTo(.settings)
        #endif
    }
}
