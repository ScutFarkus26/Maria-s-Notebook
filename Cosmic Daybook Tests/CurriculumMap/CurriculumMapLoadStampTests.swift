import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// State layer review 2026-11-22, item 16: the Three-Year View (a child's and
/// the Class Grid's) rebuilds from `onChange(of: store.loadedAt)` alone; its
/// `.task` only loads. That rests on every finished load moving `loadedAt`,
/// the first one included, so each load is followed by exactly one rebuild.
@MainActor
@Suite("Curriculum map load stamp (state layer 16)")
struct CurriculumMapLoadStampTests {

    @Test("Every finished load moves loadedAt, the first from nil")
    func everyLoadMovesTheStamp() async throws {
        let context = try CoreDataTestHelpers.makeContext()
        CoreDataTestHelpers.seedStudent(in: context, firstName: "Maya")
        CoreDataTestHelpers.seedLesson(in: context, name: "The Cell", area: "Biology", sequence: "Life")
        #expect(CoreDataTestHelpers.save(context))

        let store = CurriculumMapStore()
        #expect(store.loadedAt == nil)
        await store.load(from: context)
        let first = try #require(store.loadedAt)
        #expect(store.input != nil)

        await store.load(from: context)
        let second = try #require(store.loadedAt)
        #expect(second > first)
    }
}
