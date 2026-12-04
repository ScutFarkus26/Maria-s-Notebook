// JudaicAddOnFlags.swift
// The Jewish school add-on's switches: their iCloud key-value keys and how
// they resolve into what shows (plan "Jewish school add-on", step 1).
// Builds for iOS 18: the Daybook Assistant reads the Hebrew date switch.

import Foundation

/// Which parts of the Jewish school add-on show. Everything Jewish in the
/// notebook sits behind this; the core app is plain Montessori.
nonisolated struct JudaicAddOnFlags: Equatable, Sendable {

    /// One part of the add-on, with its own switch under the main one.
    enum Part: String, CaseIterable, Sendable {
        /// The Hebrew date and parsha: Schedules, the Calendar's Saturdays and the Assistant.
        case hebrewDate
        /// Today's This week card, its sheet and the Parsha year map.
        case thisWeek
        /// Hebrew birthdays and the born-after-sunset switch.
        case hebrewBirthdays
        /// Lessons through a Jewish lens: links to parshiyot and chagim, and adapted lessons.
        case lessonLinks
        /// The Kodesh teacher's schedule: her lane in Schedules and her groups in This week.
        case kodesh

        /// Its key in iCloud key-value settings.
        var key: String { JudaicAddOnFlags.keyPrefix + rawValue }

        var title: String {
            switch self {
            case .hebrewDate: return "Hebrew date and parsha"
            case .thisWeek: return "This week card"
            case .hebrewBirthdays: return "Hebrew birthdays"
            case .lessonLinks: return "Lessons through a Jewish lens"
            case .kodesh: return "Kodesh teacher's schedule"
            }
        }

        var detail: String {
            switch self {
            case .hebrewDate:
                return "Schedules, the Calendar's Saturdays and the Assistant: "
                    + "\"Tuesday, December 8 · 28 Kislev · Miketz\""
            case .thisWeek:
                return "On Today: the parsha, the coming chag, your lessons that connect and Hebrew birthdays. "
                    + "Tap it for the This week sheet and the Parsha year map"
            case .hebrewBirthdays:
                return "Born after sunset, the roster column, Class Glance and the child's About section"
            case .lessonLinks:
                return "Link a lesson to a parsha or a chag, and add your own adapted lessons after album lessons"
            case .kodesh:
                return "Her lane in Schedules and her groups by day in This week. Up next's \"away\" warnings "
                    + "work either way"
            }
        }
    }

    /// Every key starts with this, so `SyncedPreferencesStore` syncs them all.
    static let keyPrefix = "JudaicAddOn."
    /// The main switch.
    static let enabledKey = keyPrefix + "enabled"

    /// Whether the add-on as a whole is on.
    var isEnabled: Bool
    var hebrewDate: Bool
    var thisWeek: Bool
    var hebrewBirthdays: Bool
    var lessonLinks: Bool
    var kodesh: Bool

    /// Everything on: what a view sees where no notebook set it (previews, pictures).
    static let allOn = JudaicAddOnFlags(
        isEnabled: true, hebrewDate: true, thisWeek: true, hebrewBirthdays: true, lessonLinks: true, kodesh: true
    )
    static let allOff = JudaicAddOnFlags(
        isEnabled: false, hebrewDate: false, thisWeek: false, hebrewBirthdays: false, lessonLinks: false,
        kodesh: false
    )

    func shows(_ part: Part) -> Bool {
        switch part {
        case .hebrewDate: return hebrewDate
        case .thisWeek: return thisWeek
        case .hebrewBirthdays: return hebrewBirthdays
        case .lessonLinks: return lessonLinks
        case .kodesh: return kodesh
        }
    }

    /// What shows, from the stored switches. Nothing is written until Danny
    /// flips one, so an unset main switch follows the notebook: on when it
    /// already has Hebrew data (parsha links, a parsha-tagged lesson, a child
    /// born after sunset), off for a fresh notebook. An unset part is on.
    static func resolve(stored: (String) -> Bool?, hasHebrewData: Bool) -> JudaicAddOnFlags {
        let enabled = stored(enabledKey) ?? hasHebrewData
        func part(_ part: Part) -> Bool { enabled && (stored(part.key) ?? true) }
        return JudaicAddOnFlags(
            isEnabled: enabled,
            hebrewDate: part(.hebrewDate),
            thisWeek: part(.thisWeek),
            hebrewBirthdays: part(.hebrewBirthdays),
            lessonLinks: part(.lessonLinks),
            kodesh: part(.kodesh)
        )
    }

    /// Whether the Hebrew date line shows, read straight from iCloud
    /// key-value settings: the Daybook Assistant's reading, which compiles
    /// no notebook settings code. On Danny's own iCloud it follows his
    /// switch; on an assistant's own iCloud nothing is stored, and the line
    /// shows as it always has.
    static func showsHebrewDate(in store: NSUbiquitousKeyValueStore = .default) -> Bool {
        resolve(stored: { store.object(forKey: $0) as? Bool }, hasHebrewData: true).hebrewDate
    }
}
