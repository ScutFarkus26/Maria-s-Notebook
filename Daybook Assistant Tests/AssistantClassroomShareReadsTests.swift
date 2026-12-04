import Foundation
import CoreData
import Testing
@testable import Daybook_Assistant

// The Siri, Restock and Schedule findings of the 2026-11-03 bugs and
// efficiency hunt (docs/Reviews/Daybook Assistant bugs and efficiency
// 2026-11-03.md, #7, #25 to #31). Siri's Undo test is in `AssistantSiriTests`,
// which runs one test at a time: it uses the app's own Late and undo
// memories in standard defaults.
@Suite("Assistant classroom share reads: View only, Siri and Restock")
@MainActor
struct AssistantClassroomShareReadsTests {

    private static let viewOnlyKey = ClassroomPermissions.viewOnlyKey

    /// A stack with the classroom share's store beside the first one, as
    /// on a phone that has joined.
    private struct TwoStores {
        let stack: CoreDataStack
        let shared: NSPersistentStore
        let own: NSPersistentStore
    }

    private static func twoStores() throws -> TwoStores {
        let stack = try AssistantTestSupport.makeStack()
        let coordinator = try #require(stack.viewContext.persistentStoreCoordinator)
        let shared = try coordinator.addPersistentStore(
            type: .inMemory,
            configuration: CoreDataStack.sharedConfiguration,
            at: URL(fileURLWithPath: "/dev/null/shared-\(UUID().uuidString)")
        )
        let own = try #require(coordinator.persistentStores.first { $0 !== shared })
        return TwoStores(stack: stack, shared: shared, own: own)
    }

    // MARK: - #7

    // Siri could open the app cold and change Restock before the share's
    // permission was read, finding "can change" every time.
    @Test("View only is kept on the phone, and setting it false (a Leave) forgets it")
    func viewOnlyIsKept() {
        let was = ClassroomPermissions.shareIsViewOnly
        let stored = UserDefaults.standard.object(forKey: Self.viewOnlyKey)
        defer {
            ClassroomPermissions.shareIsViewOnly = was
            UserDefaults.standard.set(stored, forKey: Self.viewOnlyKey)
        }
        ClassroomPermissions.shareIsViewOnly = true
        #expect(UserDefaults.standard.bool(forKey: Self.viewOnlyKey))
        #expect(AssistantRestockModel.refusedByShare)

        ClassroomPermissions.shareIsViewOnly = false
        #expect(UserDefaults.standard.object(forKey: Self.viewOnlyKey) == nil)
        #expect(!AssistantRestockModel.refusedByShare)
    }

    // MARK: - #25

    @Test("Siri's saves file every classroom record they insert, Siri's own first, as the grid's do")
    func siriFilesEveryClassroomInsert() throws {
        let stack = try AssistantTestSupport.makeStack()
        let context = stack.viewContext
        let siris = CDSupplyTransaction(context: context)
        // A grid mark whose own save failed, and a need the tab hasn't saved.
        let leftover = CDAttendanceRecord(context: context)
        leftover.studentID = UUID().uuidString
        leftover.date = Date()
        let need = CDOrderItem(context: context)
        // Not a classroom type: never filed.
        _ = CDClassroomMembership(context: context)

        let filed = SiriHost.recordsToFile(created: [siris], in: context)
        #expect(filed.first === siris)
        #expect(filed.count == 3)
        #expect(Set(filed.map(ObjectIdentifier.init)) == Set([siris, leftover, need].map(ObjectIdentifier.init)))
    }

    // MARK: - #28

    @Test("Restock's level colors and tags are made once")
    func restockColorsAreMadeOnce() {
        for level in RestockLevel.allCases {
            let first = AssistantRestockStyle.level(level)
            let again = AssistantRestockStyle.level(level)
            #expect(first.fill == again.fill)
            #expect(first.border == again.border)
            #expect(first.text == again.text)
            #expect(first.detail == again.detail)
            #expect(first.barOn == again.barOn)
            #expect(first.barOff == again.barOff)
        }
        #expect(AssistantRestockStyle.level(.out).barsOutlined)
        #expect(!AssistantRestockStyle.level(.low).barsOutlined)
    }

    // MARK: - #30

    @Test("Siri's lookup by id gives one child, the roster's copy, when she has a row in both stores")
    func oneEntityPerID() throws {
        let stores = try Self.twoStores()
        let (context, shared) = (stores.stack.viewContext, stores.shared)
        let id = UUID()
        let own = AssistantTestSupport.student("Maya", "Stone", in: context)
        own.id = id
        let classroom = AssistantTestSupport.student("Maya", "Stone", in: context)
        classroom.id = id
        context.assign(classroom, to: shared)
        #expect(context.safeSave())

        let entities = StudentEntityQuery.entities(for: [id], in: context)
        #expect(entities.count == 1)
        #expect(entities.first?.id == id)
        #expect(entities.first?.displayName == "Maya")
    }

    // MARK: - #31

    @Test("An assistant's level change reads its staple's needs from the classroom share only")
    func needsReadFromTheShare() throws {
        let stores = try Self.twoStores()
        let (context, shared, own) = (stores.stack.viewContext, stores.shared, stores.own)
        let ana = AssistantRestockTestSupport.ana
        let details = RestockService.StapleDetails(name: "Paper Towels", place: "Sink", source: .office)
        let staple = try #require(RestockService.addStaple(details, by: ana, in: context)).object
        #expect(context.safeSave())
        #expect(staple.objectID.persistentStore === shared)
        // A need in the private store naming the same staple isn't the class's.
        let stray = CDOrderItem(context: context)
        stray.id = UUID()
        stray.title = "Paper Towels"
        stray.supplyID = staple.id?.uuidString
        stray.createdAt = Date()
        context.assign(stray, to: own)
        #expect(context.safeSave())

        #expect(RestockService.setLevel(staple, to: .low, by: ana, in: context))
        let open = RestockService.openNeeds(in: context, store: shared)
        #expect(open.count == 1)
        #expect(open.first?.supplyID == staple.id?.uuidString)
        #expect(stray.receivedAt == nil && !stray.isDeleted)
    }

    @Test("The join screen's Sample Class tells Siri no names")
    func sampleClassSkipsSiriNames() throws {
        let stack = try AssistantTestSupport.makeStack()
        let student = AssistantTestSupport.student("Zev", "Quill", in: stack.viewContext)
        #expect(!AssistantSiriVocabulary.refresh(for: [student], sampleChosen: true))
        #expect(!AssistantRestockVocabulary.refresh(for: [], sampleChosen: true))
    }
}
