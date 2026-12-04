import Foundation
import Testing
@testable import CosmicDaybook

/// The Class Grid's search (Phase 12 review, 2026-10-19): a field that looks
/// through something else starts empty, so a child's name never becomes a
/// lesson search.
@Suite("Class Grid search scope")
@MainActor
struct ClassGridSearchScopeTests {

    private func scope(openingOn view: ClassGridViewKind, isRegular: Bool = true) throws -> ClassGridScope {
        let suite = "ClassGridSearchScopeTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let scope = ClassGridScope(defaults: defaults)
        scope.viewDidChange(to: view, isRegular: isRegular)
        return scope
    }

    @Test("A child's name typed in By Strand doesn't become a lesson search on the Checklist")
    func childSearchClearsOnChecklist() throws {
        let scope = try scope(openingOn: .byStrand)
        scope.searchText = "Maya"
        scope.viewDidChange(to: .checklist, isRegular: true)
        #expect(scope.searchText.isEmpty)
    }

    @Test("The Checklist searches lessons, By Strand children")
    func searchTargets() {
        #expect(ClassGridViewKind.checklist.searchTarget(isRegular: false) == .lessons)
        #expect(ClassGridViewKind.byStrand.searchTarget(isRegular: true) == .children)
    }

    @Test("The grid opens on All marks, and the Checklist's lens is kept while another view shows")
    func lensKept() throws {
        let scope = try scope(openingOn: .checklist)
        #expect(scope.checklistLens == .allMarks)
        scope.checklistLens = .ready
        scope.viewDidChange(to: .byStrand, isRegular: true)
        #expect(scope.checklistLens == .ready)
    }
}
