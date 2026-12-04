import Foundation
import Testing
@testable import CosmicDaybook

/// The child's page has three tabs, Overview, Learning and Notes (students
/// essentials item 15). The tab is stored under the key the earlier pages
/// used, so every value they could have left opens the right one.
@Suite("Student page tabs")
struct StudentWorkspaceSectionTests {

    @Test("Three tabs, stored under their own names")
    func threeTabs() {
        #expect(StudentWorkspaceSection.allCases == [.overview, .learning, .notes])
        #expect(StudentWorkspaceSection.allCases.map(\.rawValue) == ["overview", "learning", "notes"])
        #expect(StudentWorkspaceSection.allCases.map(\.title) == ["Overview", "Learning", "Notes"])
        for section in StudentWorkspaceSection.allCases {
            #expect(StudentWorkspaceSection.migrating(storedValue: section.rawValue) == section)
        }
    }

    @Test("Earlier pages' tabs open the tab that holds them now")
    func earlierTabsMigrate() {
        for stored in ["observe", "meetings", "notes", "developmentalTraits"] {
            #expect(StudentWorkspaceSection.migrating(storedValue: stored) == .notes, "\(stored)")
        }
        for stored in ["progress", "history", "yearPlan", "learning"] {
            #expect(StudentWorkspaceSection.migrating(storedValue: stored) == .learning, "\(stored)")
        }
        for stored in ["overview", "files", "attendance", "", "somethingElse"] {
            #expect(StudentWorkspaceSection.migrating(storedValue: stored) == .overview, "\(stored)")
        }
    }

    @Test("The old Meetings and Developmental Traits tabs open Notes on that view")
    func notesOpensOnTheOldTab() {
        #expect(StudentWorkspaceSection.notesMode(storedValue: "meetings") == .meetings)
        #expect(StudentWorkspaceSection.notesMode(storedValue: "developmentalTraits") == .characteristics)
        #expect(StudentWorkspaceSection.notesMode(storedValue: "observe") == .observations)
        #expect(StudentWorkspaceSection.notesMode(storedValue: "notes") == .observations)
        #expect(StudentNotesWorkspace.Mode.allCases.map(\.title) == ["Observations", "Meetings", "Characteristics"])
    }
}
