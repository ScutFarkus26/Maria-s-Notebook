import Combine
import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Strand order (plan "Library essentials", Step 3): an area's sub-areas run in
/// their strands' places (`CDStrand.orderIndex`), the unfiled band keeps the slot
/// the key-value order gives it, a move saves the strands first and leaves a
/// sub-area the grid doesn't show in its slot, and a rename keeps both the
/// strand's place and every child's current Up next strand.
///
/// The cases that touch the key-value order write the real store under an area
/// name unique to this run, and clear what they wrote.
@Suite("Strand order", .serialized)
@MainActor
struct StrandOrderTests {

    private let area = "StrandOrderTest-\(UUID().uuidString)"

    private func clearStoredOrders() {
        let store = SyncedPreferencesStore.shared
        for key in store.storedKeys(withPrefix: FilterOrderStore.sequenceOrderKeyPrefix)
        where key.contains(area.lowercased()) {
            store.remove(key: key)
        }
        FilterOrderStore.resetCache()
    }

    /// Lessons filed under `area`, each linked to its strand the way every
    /// write path links it.
    @discardableResult
    private func file(
        _ filings: [(name: String, sequence: String)], area: String? = nil, in context: NSManagedObjectContext
    ) -> [CDLesson] {
        let lessons = filings.map {
            CoreDataTestHelpers.seedLesson(in: context, name: $0.name, area: area ?? self.area, sequence: $0.sequence)
        }
        for lesson in lessons { StrandService.assign(lesson) }
        return lessons
    }

    private func saveOrder(_ order: [String], in context: NSManagedObjectContext) {
        #expect(SubAreaOrder.save(order, area: area, in: context, using: { $0.safeSave() }))
        FilterOrderStore.resetCache()
    }

    // MARK: - Reading

    @Test("The order is the strands' places, with the unfiled band at its key-value slot")
    func strandsHoldTheOrder() throws {
        defer { clearStoredOrders() }
        clearStoredOrders()
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        file([("Cube", "Algebra"), ("Beads", "Decimal System"), ("Ratio", "Fractions"), ("Story", "")], in: context)
        #expect(CoreDataTestHelpers.save(context))
        saveOrder(["Fractions", "", "Algebra", "Decimal System"], in: context)

        let places = try #require(StrandService.orderedPlaces(inArea: area, in: context))
        #expect(places.map(\.name) == ["Fractions", "Algebra", "Decimal System"])
        #expect(places.map(\.place) == [0, 2, 3], "each strand's slot in the whole order")
        let named = ["Algebra", "Decimal System", "Fractions"]
        #expect(SubAreaOrder.withUngrouped(named, hasUngrouped: true, area: area, in: context)
            == ["Fractions", "", "Algebra", "Decimal System"])

        // An older build's reorder reaches only the key-value order: the strands still lead.
        FilterOrderStore.saveSequenceOrder(["Decimal System", "Algebra", "Fractions", "Ungrouped"], for: area)
        #expect(FilterOrderStore.loadSequenceOrder(for: area, existing: named, in: context)
            == ["Fractions", "Algebra", "Decimal System"])
        // With no context (an area with no strands) the key-value order is read.
        #expect(FilterOrderStore.loadSequenceOrder(for: area, existing: named, in: nil)
            == ["Decimal System", "Algebra", "Fractions"])
    }

    // MARK: - Moving

    @Test("A Class Grid move leaves a sub-area holding only notes in its slot")
    func notesOnlyStrandKeepsItsSlot() throws {
        defer { clearStoredOrders() }
        clearStoredOrders()
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada", lastName: "Test")
        let lessons = file(
            [("Cube", "Algebra"), ("Read first", "Introduction"), ("Beads", "Decimal System"), ("Story", "")],
            in: context
        )
        lessons[1].isTeacherNote = true
        #expect(CoreDataTestHelpers.save(context))
        saveOrder(["Algebra", "Introduction", "Decimal System", ""], in: context)

        let viewModel = ClassAreaChecklistViewModel()
        viewModel.selectedArea = area
        viewModel.loadData(context: context)
        viewModel.applyVisibilityFilter(context: context, show: true, namesRaw: "")
        #expect(viewModel.visibleSequences == ["Algebra", "Decimal System", ""], "the grid shows no notes")

        viewModel.moveSequence("Decimal System", by: -1)

        #expect(viewModel.visibleSequences == ["Decimal System", "Algebra", ""])
        #expect(!context.hasChanges, "the strands' places are saved")
        #expect(StrandService.orderedNames(inArea: area, in: context) == ["Decimal System", "Introduction", "Algebra"])
        FilterOrderStore.resetCache()
        // The map reads every lesson, notes included: Introduction is where it was.
        let named = LessonsViewModel().groups(for: area, lessons: lessons)
        #expect(SubAreaOrder.withUngrouped(named, hasUngrouped: true, area: area, in: context)
            == ["Decimal System", "Introduction", "Algebra", ""])
        let key = FilterOrderStore.sequenceOrderKeyPrefix + area.normalizedForComparison()
        #expect(SyncedPreferencesStore.shared.get(key: key) as? [String]
            == ["Decimal System", "Introduction", "Algebra", "Ungrouped"], "older builds read the same order")
    }

    @Test("reorder_lessons' sub_areas saves the strands' places, twice in a row on one notebook")
    func mcpReorderSavesThePlaces() async throws {
        defer { clearStoredOrders() }
        clearStoredOrders()
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        file([("Cube", "Algebra"), ("Beads", "Decimal System"), ("Ratio", "Fractions"), ("Story", "")], in: context)
        #expect(CoreDataTestHelpers.save(context))
        let tools = MCPNotebookTools.makeTools(context: { context })
        let reorder = try #require(tools.first { $0.name == "reorder_lessons" })
        let key = FilterOrderStore.sequenceOrderKeyPrefix + area.normalizedForComparison()

        _ = try await reorder.handler([
            "area": .string(area), "sub_areas": .array([.string("Fractions"), .string("Ungrouped")])
        ])
        #expect(StrandService.orderedNames(inArea: area, in: context) == ["Fractions", "Algebra", "Decimal System"])
        #expect(!context.hasChanges, "the places are saved")
        #expect(SyncedPreferencesStore.shared.get(key: key) as? [String]
            == ["Fractions", "Ungrouped", "Algebra", "Decimal System"])

        // A second call on the same notebook, after the first one's save.
        FilterOrderStore.resetCache()
        _ = try await reorder.handler([
            "area": .string(area), "sub_areas": .array([.string("Decimal System")])
        ])
        #expect(StrandService.orderedNames(inArea: area, in: context) == ["Decimal System", "Fractions", "Algebra"])
        #expect(!context.hasChanges)
        #expect(SyncedPreferencesStore.shared.get(key: key) as? [String]
            == ["Decimal System", "Fractions", "Ungrouped", "Algebra"])
    }

    @Test("A failed save puts the strands back and writes no key-value order")
    func failedSaveWritesNothing() throws {
        defer { clearStoredOrders() }
        clearStoredOrders()
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        file([("Cube", "Algebra"), ("Beads", "Decimal System")], in: context)
        #expect(CoreDataTestHelpers.save(context))
        saveOrder(["Algebra", "Decimal System"], in: context)

        let saved = SubAreaOrder.save(["Decimal System", "Algebra"], area: area, in: context, using: { _ in false })

        #expect(!saved)
        #expect(StrandService.orderedNames(inArea: area, in: context) == ["Algebra", "Decimal System"])
        #expect(!context.hasChanges)
        FilterOrderStore.resetCache()
        #expect(FilterOrderStore.loadSequenceOrder(for: area, existing: ["Algebra", "Decimal System"], in: nil)
            == ["Algebra", "Decimal System"])
    }

    // MARK: - Renaming

    @Test("A rename keeps the strand's place and the unfiled band's, and takes along an unlinked lesson")
    func renameKeepsThePlace() throws {
        defer { clearStoredOrders() }
        clearStoredOrders()
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        file([("Cube", "Algebra"), ("Ratio", "Fractions"), ("Story", "")], in: context)
        // Filed under the old name by an older build: no strand link.
        let unlinked = CoreDataTestHelpers.seedLesson(in: context, name: "Halves", area: area, sequence: "Fractions")
        #expect(unlinked.strandID == nil)
        #expect(CoreDataTestHelpers.save(context))
        saveOrder(["Fractions", "", "Algebra"], in: context)
        let before = SubAreaOrder.withUngrouped(["Algebra", "Fractions"], hasUngrouped: true, area: area, in: context)
        #expect(before == ["Fractions", "", "Algebra"])

        let strand = try #require(StrandService.Index(context: context).strand(area: area, name: "Fractions"))
        let id = strand.id
        #expect(try StrandService.rename(strand, to: "Parts") == 2)
        #expect(CoreDataTestHelpers.save(context))
        FilterOrderStore.resetCache()

        #expect(strand.id == id)
        #expect(SubAreaOrder.withUngrouped(["Algebra", "Parts"], hasUngrouped: true, area: area, in: context)
            == ["Parts", "", "Algebra"])
        #expect(unlinked.sequence == "Parts")
        #expect(unlinked.strandID == id?.uuidString)
    }

    @Test("A rename keeps a child's current Up next strand and the lesson she is offered")
    func renameKeepsTheChildsStrand() throws {
        let context = try CoreDataTestHelpers.makeContext()
        func lessons(_ sequence: String) -> [CDLesson] {
            (1...3).map { number in
                let lesson = CoreDataTestHelpers.seedLesson(
                    in: context, name: "\(sequence) \(number)", area: "Math", sequence: sequence
                )
                lesson.orderInSequence = Int64(number)
                StrandService.assign(lesson)
                return lesson
            }
        }
        let fractions = lessons("Fractions")
        let numeration = lessons("Numeration")
        let child = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava", lastName: "Upper", level: .upper)
        _ = PresentationFactory.makePresented(
            lesson: fractions[0], students: [child], presentedAt: try CoreDataTestHelpers.day("2026-11-02"),
            context: context
        )
        #expect(CoreDataTestHelpers.save(context))
        let ava = try #require(child.id?.uuidString)
        let ledger = UpNextLedger.inMemory()
        ledger.withPickRecords(in: context).setStrands(
            [UpNextStrand(area: "Math", sequence: "Numeration")], subject: .math, for: ava
        )
        #expect(CoreDataTestHelpers.save(context))
        let today = try CoreDataTestHelpers.day("2026-11-30")
        let first = try #require(numeration[0].id?.uuidString)
        let orderBefore = StrandService.orderedNames(inArea: "Math", in: context)

        func offered() -> (strands: [UpNextStrand]?, lessons: [String]) {
            let loaded = UpNextLoader(context: context, ledger: ledger).load(today: today)
            let result = UpNextEngine.plan(loaded.input)
            let week = ([result.today] + result.preview).flatMap(\.picks).filter { $0.children.contains(ava) }
            return (loaded.input.currentStrands[ava]?[.math], week.map(\.lessonID))
        }
        let before = offered()
        #expect(before.strands == [UpNextStrand(area: "Math", sequence: "Numeration")])
        #expect(before.lessons.first == first)

        let strand = try #require(StrandService.Index(context: context).strand(area: "Math", name: "Numeration"))
        try StrandService.rename(strand, to: "Number Sense")
        #expect(CoreDataTestHelpers.save(context))

        let after = offered()
        #expect(after.strands == [UpNextStrand(area: "Math", sequence: "Number Sense")])
        #expect(after.lessons.first == first, "the same lesson, under the new name")
        #expect(StrandService.orderedNames(inArea: "Math", in: context)
            == orderBefore?.map { $0 == "Numeration" ? "Number Sense" : $0 })
    }

    // MARK: - Another device

    @MainActor
    private final class Counter { var count = 0 }

    @Test("A strand from another device reloads the open screens' order")
    func remoteStrandChangeReloads() async throws {
        #expect(PersistentHistoryProcessor.presentationEntityNames.contains(FilterOrderStore.strandEntityName))
        let counter = Counter()
        let subscription = FilterOrderStore.remoteSequenceOrderChanges().sink { _ in
            MainActor.assumeIsolated { counter.count += 1 }
        }
        defer { subscription.cancel() }

        PersistentHistoryProcessor.postEntityNotifications(for: ["Note"])
        try await Task.sleep(for: .milliseconds(600))
        #expect(counter.count == 0, "a batch with no strand leaves the order alone")

        PersistentHistoryProcessor.postEntityNotifications(for: [FilterOrderStore.strandEntityName, "Note"])
        let deadline = ContinuousClock.now + .seconds(10)
        while counter.count == 0, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(counter.count == 1)
    }
}
