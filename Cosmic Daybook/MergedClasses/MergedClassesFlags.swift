// MergedClassesFlags.swift
// The Merged classes add-on's switch: its iCloud key-value keys and how an
// unset switch resolves (plan "Merged classes add-on"). Pure, so every
// device resolves the same notebook the same way.
//
// Never read by attendance, ParentLocker or the Daybook Assistant: Danny,
// 2026-12-13, "Attendance should stay the same for me and the assistants".

import Foundation

nonisolated enum MergedClassesFlags {
    /// Every key starts with this, so `SyncedPreferencesStore` syncs them all.
    static let keyPrefix = "MergedClassesAddOn."
    /// The main switch (Bool). Unset follows the notebook.
    static let enabledKey = keyPrefix + "enabled"
    /// The add-on's settings (`MergedClassesSettings`, JSON). Unset reads the
    /// older Up next and Schedules setup every time (`MergedClassesLegacy`).
    static let settingsKey = keyPrefix + "settings"

    /// Whether the add-on is on. Nothing is written until the teacher flips
    /// the switch, so an unset one follows the notebook: on when it has
    /// children of the other class and they already have a time set up
    /// (saved Up next days, or a block the guide teaches in the adolescent
    /// room), off otherwise, so a fresh notebook starts off.
    static func resolve(stored: Bool?, hasOtherClassChildren: Bool, hasLegacySetup: Bool) -> Bool {
        stored ?? (hasOtherClassChildren && hasLegacySetup)
    }
}
