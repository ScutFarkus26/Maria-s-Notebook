import Foundation

// MARK: - Settings Category

/// The sidebar's six categories, one job each (regrouped 2026-09-29, ten
/// became six 2026-11-03, and Templates left 2026-11-22; Add-ons came 2026-12-04). The cards inside
/// each one, and what search finds them by, live in `SettingsCopy.Group`. The open category is saved by raw
/// value, so a retired one is read through `init(storedValue:)`, never renamed.
enum SettingsCategory: String, CaseIterable, Identifiable, Hashable {
    case schoolYear
    /// The year-at-a-glance calendar, the sidebar's Calendar until 2026-12-12.
    case schoolCalendar
    case upNext
    case schedules
    case classroom
    case lookAndFeel
    case addOns
    case syncBackup
    case intelligence

    var id: String { rawValue }

    /// Raw values a selection may still hold, and the category that took each
    /// over: older builds' names, the four retired 2026-11-03 (Overview
    /// is now the status row at the top of the list), and Templates, whose
    /// custom meeting templates were taken out on 2026-11-22.
    static let aliases: [String: SettingsCategory] = [
        "overview": .schoolYear,
        "messages": .lookAndFeel,
        "connections": .intelligence,
        "troubleshooting": .syncBackup,
        "general": .schoolYear,
        "dataSync": .syncBackup,
        "backup": .syncBackup,
        "communication": .lookAndFeel,
        "aiFeatures": .intelligence,
        "database": .syncBackup,
        "advanced": .syncBackup,
        "templates": .schoolYear
    ]

    /// The category Settings opens on when nothing usable is saved.
    static let landing: SettingsCategory = .schoolYear

    /// Reads a saved selection, including one an older build saved before the
    /// categories were regrouped.
    init?(storedValue: String) {
        guard let category = SettingsCategory(rawValue: storedValue) ?? Self.aliases[storedValue] else {
            return nil
        }
        self = category
    }

    // MARK: - Sidebar Sections

    enum Section: CaseIterable, Hashable {
        case yourClassroom
        case beyondTheNotebook

        var title: String {
            switch self {
            case .yourClassroom: return "Your classroom"
            case .beyondTheNotebook: return "Beyond the notebook"
            }
        }
    }

    var section: Section {
        switch self {
        case .schoolYear, .schoolCalendar, .upNext, .schedules, .classroom, .lookAndFeel, .addOns:
            return .yourClassroom
        case .syncBackup, .intelligence: return .beyondTheNotebook
        }
    }

    // MARK: - Labels

    var displayName: String {
        switch self {
        case .schoolYear: return "School year"
        case .schoolCalendar: return "School calendar"
        case .upNext: return "Up next"
        case .schedules: return "Schedules"
        case .classroom: return "Classroom sharing"
        case .lookAndFeel: return "Look and feel"
        case .addOns: return "Add-ons"
        case .syncBackup: return "Sync and backup"
        case .intelligence: return "Connections"
        }
    }

    var subtitle: String {
        switch self {
        case .schoolYear: return "When the year starts, days off, a new year"
        case .schoolCalendar: return "Each day's notes, holidays and events"
        case .upNext: return "Subjects, rules, special cases"
        case .schedules: return "The week's schedules, the school day, blocks"
        case .classroom: return "Share the classroom with your assistant"
        case .lookAndFeel: return "Age colors, quick capture, messages"
        case .addOns: return "Jewish school, merged classes"
        case .syncBackup: return "iCloud, backups, repairs"
        case .intelligence:
            // Claude Desktop is on the Mac only.
            #if os(macOS)
            return "Claude, Siri, Calendar, albums"
            #else
            return "Siri, Calendar, Tide, albums"
            #endif
        }
    }

    var icon: String {
        switch self {
        case .schoolYear: return "calendar"
        case .schoolCalendar: return "calendar.day.timeline.leading"
        case .upNext: return "list.number"
        case .schedules: return "clock"
        case .classroom: return "person.2.fill"
        case .lookAndFeel: return "paintpalette.fill"
        case .addOns: return "puzzlepiece.extension.fill"
        case .syncBackup: return "icloud.fill"
        case .intelligence: return "link"
        }
    }

    // MARK: - Search

    /// The cards this build shows in the category.
    var groups: [SettingsCopy.Group] {
        SettingsCopy.Group.allCases.filter { $0.category == self && $0.isAvailable }
    }

    /// Case- and diacritic-insensitive match on the category's name or any of its cards.
    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        if displayName.localizedStandardContains(query) || subtitle.localizedStandardContains(query) {
            return true
        }
        return groups.contains { $0.matches(query) }
    }

    static var visibleCategories: [SettingsCategory] { allCases }

    /// A category whose pane is a whole page, shown without the panes' scroll
    /// view and card width: the calendar fills it, and Schedules' week sits
    /// beside its Block time panel on the Mac.
    var isFullPage: Bool { self == .schoolCalendar || self == .schedules }
}
