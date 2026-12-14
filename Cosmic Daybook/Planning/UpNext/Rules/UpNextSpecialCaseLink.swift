//
//  UpNextSpecialCaseLink.swift
//  Cosmic Daybook
//
//  A Why line that names a special case opens it (plan "Up next in three
//  layers", step 6): Settings › Up next, scrolled to that special case's
//  row, which is outlined for a moment. The row to show waits in this
//  device's defaults until the Special cases list appears (or, already on
//  screen, sees it change) and takes it.
//

import Foundation

enum UpNextSpecialCaseLink {
    /// The special case waiting to be shown (its id), on this device only.
    static let pendingKey = "settings.upNext.openSpecialCase"

    /// The scroll target of a special case's row.
    static func anchor(_ id: String) -> String { "upNext.specialCase.\(id)" }

    /// Opens Settings › Up next on the special case `id`: the Settings
    /// window on the Mac (`openSettingsWindow`), the Settings page elsewhere.
    @MainActor
    static func open(_ id: String, router: AppRouter, openSettingsWindow: () -> Void) {
        UserDefaults.standard.set(id, forKey: pendingKey)
        UserDefaults.standard.set(SettingsCategory.upNext.rawValue, forKey: UserDefaultsKeys.settingsSelectedCategory)
        #if os(macOS)
        openSettingsWindow()
        #else
        router.navigateTo(.settings)
        #endif
    }
}
