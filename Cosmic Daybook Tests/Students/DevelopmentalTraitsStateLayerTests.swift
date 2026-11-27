import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// State layer review 2026-11-22, items 14 and 21 on Developmental Traits:
/// the notes come from a fetch bounded by the time range rather than every
/// note, and each card is identified by its characteristic, so a reload
/// keeps the same cards.
@MainActor
@Suite("Developmental traits fetch and card ids (state layer 14, 21)")
struct DevelopmentalTraitsStateLayerTests {

    @Test("Only her tagged notes inside the range count, and the cards keep their ids across loads")
    func rangeAndStableIDs() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let ada = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada")
        let bea = CoreDataTestHelpers.seedStudent(in: context, firstName: "Bea")
        let adaID = try #require(ada.id)
        let beaID = try #require(bea.id)
        let reasoning = DevelopmentalCharacteristic.reasoningMind.tag

        func note(_ scope: NoteScope, daysAgo: Double, tags: [String]) -> CDNote {
            let note = CoreDataTestHelpers.seedNote(in: context, body: "Asked why.")
            note.scope = scope
            note.tagsArray = tags
            note.createdAt = Date().addingTimeInterval(-daysAgo * 86_400)
            return note
        }
        let recent = note(.student(adaID), daysAgo: 3, tags: [reasoning])
        let group = note(.students([adaID, beaID]), daysAgo: 10, tags: [reasoning])
        _ = note(.student(adaID), daysAgo: 200, tags: [reasoning])  // outside the quarter
        _ = note(.student(beaID), daysAgo: 3, tags: [reasoning])  // someone else's
        _ = note(.all, daysAgo: 3, tags: [reasoning])  // the class's
        _ = note(.student(adaID), daysAgo: 3, tags: [])  // not a trait
        #expect(CoreDataTestHelpers.save(context))

        let model = DevelopmentalTraitsViewModel()
        model.studentID = adaID
        model.timeRange = .quarter
        model.loadData(context: context)

        #expect(model.totalTraitObservations == 2)
        #expect(Set(model.recentObservations.map(\.id)) == Set([recent.id, group.id].compactMap { $0 }))
        let reasoningCard = model.traitCards.first { $0.characteristic == .reasoningMind }
        #expect(reasoningCard?.observationCount == 2)

        let firstIDs = model.traitCards.map(\.id)
        model.loadData(context: context)
        #expect(model.traitCards.map(\.id) == firstIDs)
        #expect(firstIDs == model.traitCards.map(\.characteristic))
    }
}
