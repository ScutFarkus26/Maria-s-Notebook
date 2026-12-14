import Foundation
import Testing
@testable import CosmicDaybook

/// Pins where a search lands inside a category: the first card that matches,
/// in the order the pane shows its cards.
@Suite("Settings search")
struct SettingsSearchTests {

    @Test("No query, or only spaces, finds no card to jump to")
    func emptyQuery() {
        for category in SettingsCategory.allCases {
            #expect(SettingsSearch.firstMatchingGroup(in: category, query: "") == nil)
            #expect(SettingsSearch.firstMatchingGroup(in: category, query: "   ") == nil)
            #expect(SettingsSearch.matchingGroups(in: category, query: " ").isEmpty)
        }
        #expect(!SettingsSearch.isSearching(" \n"))
        #expect(SettingsSearch.isSearching(" backup "))
    }

    @Test("A control's label finds its card")
    func keywordFindsCard() {
        #expect(SettingsSearch.firstMatchingGroup(in: .syncBackup, query: "Include note photos") == .backupSchedule)
        #expect(SettingsSearch.firstMatchingGroup(in: .syncBackup, query: "Back up now") == .backups)
        #expect(SettingsSearch.firstMatchingGroup(in: .syncBackup, query: "restore from a backup") == .backups)
        #expect(SettingsSearch.firstMatchingGroup(in: .syncBackup, query: "reset local cache") == .maintenance)
        #expect(SettingsSearch.firstMatchingGroup(in: .lookAndFeel, query: "pie menu") == .quickCapture)
        #expect(SettingsSearch.firstMatchingGroup(in: .addOns, query: "Lesson group size") == .mergedClasses)
        #expect(SettingsSearch.firstMatchingGroup(in: .addOns, query: "joins sometimes") == .mergedClasses)
        // School year's cards are being split up; ask by words, not by card.
        for query in ["rollover", "days off"] {
            let group = SettingsSearch.firstMatchingGroup(in: .schoolYear, query: query)
            #expect(group?.category == .schoolYear, "\(query) finds no School year card")
        }
    }

    @Test("Matching ignores case and accents")
    func caseAndDiacritics() {
        #expect(SettingsSearch.firstMatchingGroup(in: .lookAndFeel, query: "QUICK CAPTURE") == .quickCapture)
        #expect(SettingsSearch.firstMatchingGroup(in: .lookAndFeel, query: "PARENTLOCKER") == .attendanceEmail)
        #expect(SettingsSearch.firstMatchingGroup(in: .intelligence, query: "sirì") == .siri)
    }

    @Test("Several matches land on the first card the pane shows")
    func firstInPaneOrder() {
        // "Sync" is on the iCloud card and, below it in the same pane, the Sync history card.
        #expect(SettingsSearch.firstMatchingGroup(in: .syncBackup, query: "sync") == .iCloud)
        #expect(SettingsSearch.matchingGroups(in: .syncBackup, query: "sync").contains(.syncHistory))
        // The pane's cards in order: "to-dos" lands on Tide.
        #expect(SettingsSearch.firstMatchingGroup(in: .intelligence, query: "to-dos") == .tide)
    }

    @Test("Sync and backup's rare cards sit under Advanced; search opens it first")
    func advancedCards() {
        #expect(SettingsSearch.firstMatchingGroup(in: .syncBackup, query: "sync details") == .syncHistory)
        #expect(SettingsSearch.firstMatchingGroup(in: .syncBackup, query: "back up every") == .backupSchedule)
        #expect(SettingsSearch.firstMatchingGroup(in: .syncBackup, query: "export settings") == .settingsTransfer)
        #expect(SettingsSearch.firstMatchingGroup(in: .syncBackup, query: "re-download") == .maintenance)
        let advanced: [SettingsCopy.Group] = [
            .syncHistory, .backupSchedule, .settingsTransfer, .maintenance, .cleanUp, .libraryCheck
        ]
        for group in SettingsCopy.Group.allCases where group.category == .syncBackup {
            #expect(group.isInSyncBackupAdvanced == advanced.contains(group), "\(group)")
        }
        #if os(macOS)
        #expect(SettingsSearch.firstMatchingGroup(in: .syncBackup, query: "leftovers") == .cleanUp)
        #endif
    }

    @Test("A card in another category is never the jump target")
    func staysInCategory() {
        #expect(SettingsSearch.firstMatchingGroup(in: .schoolYear, query: "backup") == nil)
        #expect(SettingsSearch.firstMatchingGroup(in: .lookAndFeel, query: "Include note photos") == nil)
        for category in SettingsCategory.allCases {
            for group in SettingsSearch.matchingGroups(in: category, query: "a") {
                #expect(group.category == category)
            }
        }
    }
}
