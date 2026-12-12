import Foundation
import Testing
@testable import CosmicDaybook

/// Pins the five Settings categories' saved raw values and the aliases for
/// the four retired 2026-11-03 and Templates (2026-11-22), so a selection an older build saved still
/// opens the category that took it over.
@Suite("Settings category aliases")
struct SettingsCategoryAliasTests {

    @Test(
        "A retired category's saved selection opens the one that absorbed it",
        arguments: [
            ("overview", SettingsCategory.schoolYear),
            ("messages", .lookAndFeel),
            ("connections", .intelligence),
            ("troubleshooting", .syncBackup),
            ("templates", .schoolYear)
        ]
    )
    func retiredCategoriesLand(stored: String, category: SettingsCategory) {
        #expect(SettingsCategory(rawValue: stored) == nil, "\(stored) is a case again")
        #expect(SettingsCategory(storedValue: stored) == category)
    }

    @Test("The nine raw values are the saved ones, never renamed")
    func rawValuesArePinned() {
        #expect(SettingsCategory.allCases.map(\.rawValue)
            == ["schoolYear", "schoolCalendar", "upNext", "schedules", "classroom", "lookAndFeel", "addOns",
                "syncBackup", "intelligence"])
        // The landings Calendar and Schedules use name real categories.
        #expect(SettingsCategory(rawValue: SettingsLanding.schoolCalendar.rawValue) == .schoolCalendar)
        #expect(SettingsCategory(rawValue: SettingsLanding.schedules.rawValue) == .schedules)
        for category in SettingsCategory.allCases {
            #expect(SettingsCategory(storedValue: category.rawValue) == category)
        }
    }

    @Test("Every alias lands on a live category, and none shadows a case")
    func aliasesAreSound() {
        for (stored, category) in SettingsCategory.aliases {
            #expect(SettingsCategory(rawValue: stored) == nil, "\(stored) shadows a case")
            #expect(SettingsCategory.allCases.contains(category))
        }
    }

    @Test("Nothing saved, or something unknown, opens on School year")
    func landing() {
        #expect(SettingsCategory(storedValue: "") == nil)
        #expect(SettingsCategory(storedValue: "somethingElse") == nil)
        #expect(SettingsCategory.landing == .schoolYear)
    }

    @Test("A card moved with its category")
    func cardsMoved() {
        #expect(SettingsCopy.Group.attendanceEmail.category == .lookAndFeel)
        #expect(SettingsCopy.Group.appleCalendar.category == .intelligence)
        #expect(SettingsCopy.Group.tide.category == .intelligence)
        #expect(SettingsCopy.Group.syncHistory.category == .syncBackup)
        #expect(SettingsCopy.Group.maintenance.category == .syncBackup)
        // Up next left School year for a category of its own (plan "Up next running list").
        #expect(SettingsCopy.Group.upNext.category == .upNext)
        #expect(SettingsCopy.Group.notesForClaude.category == .upNext)
        #expect(SettingsCopy.Group.schoolDay.category == .schedules)
    }
}
