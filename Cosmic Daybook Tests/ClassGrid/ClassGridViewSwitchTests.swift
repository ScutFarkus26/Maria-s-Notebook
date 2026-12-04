import Foundation
import Testing
@testable import CosmicDaybook

/// The Class Grid's one screen with two views: the switch, the old destinations
/// opening it on By Strand, and the area, search and children filter carrying
/// across views (`ClassGridScope`).
@Suite("Class Grid view switch")
@MainActor
struct ClassGridViewSwitchTests {

    private func isolatedDefaults() throws -> UserDefaults {
        let suite = "ClassGridViewSwitchTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test("Two views, Checklist and By Strand (Three Years and Children folded into By Strand)")
    func twoViews() {
        #expect(ClassGridViewKind.allCases.map(\.title) == ["Checklist", "By Strand"])
        #expect(ClassGridViewKind.allCases.map(\.rawValue) == ["checklist", "byStrand"])
    }

    @Test("Each old destination opens the Class Grid on its view, Three-Year View and Progress on By Strand")
    func destinationsOpenTheirView() {
        #expect(ClassGridViewKind.opening(.planningChecklist) == .checklist)
        #expect(ClassGridViewKind.opening(.curriculumMap) == .byStrand)
        #expect(ClassGridViewKind.opening(.progressDashboard) == .byStrand)
        #expect(ClassGridViewKind.opening(.lessonRecall) == nil)
        #expect(ClassGridViewKind.opening(.today) == nil)

        #expect(ClassAreaChecklistView().initialView == .checklist)
        #expect(ClassGridView(initialView: .byStrand).initialView == .byStrand)
        #expect(ClassGridView().initialView == .checklist)
    }

    @Test("Both views open on the Checklist's remembered area")
    func checklistKeepsItsArea() throws {
        let defaults = try isolatedDefaults()
        defaults.set("Geometry", forKey: UserDefaultsKeys.checklistSelectedArea)
        let scope = ClassGridScope(defaults: defaults)

        #expect(scope.area == nil)
        #expect(scope.menuTitle == "Geometry")
        #expect(scope.checklistAreaToShow == "Geometry")
        #expect(scope.searchPrompt(for: .checklist) == "Search Geometry")
        #expect(scope.searchPrompt(for: .byStrand) == "Search children")
    }

    @Test("An area picked in either view is the other's, and the Checklist remembers it")
    func areaCarriesAcross() throws {
        let defaults = try isolatedDefaults()
        let scope = ClassGridScope(defaults: defaults)

        scope.pick(area: "Math")
        #expect(scope.menuTitle == "Math")
        #expect(scope.checklistAreaToShow == "Math")
        #expect(defaults.string(forKey: UserDefaultsKeys.checklistSelectedArea) == "Math")
    }

    @Test("The Checklist moving itself (a deep link) moves the menu with it")
    func checklistMovesTheMenu() throws {
        let defaults = try isolatedDefaults()
        let scope = ClassGridScope(defaults: defaults)

        scope.checklistDidShow(area: "Language")
        #expect(scope.area == nil)
        #expect(scope.menuTitle == "Language")

        // A picked area follows the Checklist to its new one.
        scope.pick(area: "Math")
        scope.checklistDidShow(area: "Geometry")
        #expect(scope.area == "Geometry")
        #expect(defaults.string(forKey: UserDefaultsKeys.checklistSelectedArea) == "Geometry")
    }
}
