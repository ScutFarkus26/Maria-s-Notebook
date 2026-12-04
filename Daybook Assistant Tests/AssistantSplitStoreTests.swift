import Foundation
import CoreData
import Testing
@testable import Daybook_Assistant

extension AssistantIdentitySuites {

    // The app runs on two stores, as on a phone: the class in the shared store,
    // and in the private store anything else the Apple Account keeps (a
    // notebook of her own, say). The other suites use one in-memory store.
    @Suite("Assistant on two stores")
    @MainActor
    struct AssistantSplitStoreTests {

        @Test("The shared store holds Restock's staples, their history and the needs (schema 15)")
        func sharedStoreTakesRestock() throws {
            let model = try CoreDataStack.sharedModel()
            let shared = Set(
                (model.entities(forConfigurationName: CoreDataStack.sharedConfiguration) ?? []).compactMap(\.name)
            )
            #expect(["Supply", "SupplyTransaction", "OrderItem"].allSatisfy(shared.contains))
            let context = try AssistantTestSupport.splitContext()
            let sharedStore = try AssistantTestSupport.store(CoreDataStack.sharedConfiguration, in: context)
            let staple = NSEntityDescription.insertNewObject(forEntityName: "Supply", into: context)
            staple.setValue(UUID(), forKey: "id")
            let history = NSEntityDescription.insertNewObject(forEntityName: "SupplyTransaction", into: context)
            history.setValue(UUID(), forKey: "id")
            history.setValue(staple, forKey: "supply")
            let need = NSEntityDescription.insertNewObject(forEntityName: "OrderItem", into: context)
            need.setValue(UUID(), forKey: "id")
            for row in [staple, history, need] { context.assign(row, to: sharedStore) }
            #expect(context.safeSave())
            #expect([staple, history, need].allSatisfy { $0.objectID.persistentStore == sharedStore })
        }

        @Test("The shared store holds Schedules' lanes, blocks, day changes and bookings (schema 20)")
        func sharedStoreTakesSchedules() throws {
            let names = ["TimetableLane", "TimetableBlock", "TimetableChange", "TimetableBooking"]
            let model = try CoreDataStack.sharedModel()
            let shared = Set(
                (model.entities(forConfigurationName: CoreDataStack.sharedConfiguration) ?? []).compactMap(\.name)
            )
            #expect(names.allSatisfy(shared.contains))
            #expect(!names.contains(where: ClassroomPermissions.assistantWritableEntities.contains), "she only reads")
            let context = try AssistantTestSupport.splitContext()
            let sharedStore = try AssistantTestSupport.store(CoreDataStack.sharedConfiguration, in: context)
            let rows = names.map { name in
                let row = NSEntityDescription.insertNewObject(forEntityName: name, into: context)
                row.setValue(UUID(), forKey: "id")
                context.assign(row, to: sharedStore)
                return row
            }
            #expect(context.safeSave())
            #expect(rows.allSatisfy { $0.objectID.persistentStore == sharedStore })
        }

        @Test("Her name goes into the shared store, and names are read only from the classroom share (schema 16)")
        func namesLiveInTheShare() async throws {
            let model = try CoreDataStack.sharedModel()
            let sharedTypes = model.entities(forConfigurationName: CoreDataStack.sharedConfiguration) ?? []
            #expect(sharedTypes.contains { $0.name == "ClassroomPerson" })
            let context = try AssistantTestSupport.splitContext()
            let sharedStore = try AssistantTestSupport.store(CoreDataStack.sharedConfiguration, in: context)
            let privateStore = try AssistantTestSupport.store(CoreDataStack.privateConfiguration, in: context)

            // A notebook of her own on the same Apple Account, where she's the guide.
            let ownNotebook = CDClassroomPerson(context: context)
            context.assign(ownNotebook, to: privateStore)
            ownNotebook.recordName = "_ana"
            ownNotebook.role = .leadGuide
            ownNotebook.displayName = "Ms. A"
            // Her guide's row, as the share brings it.
            let guide = CDClassroomPerson(context: context)
            context.assign(guide, to: sharedStore)
            guide.recordName = "_guide"
            guide.role = .leadGuide
            guide.displayName = "Danny"
            #expect(context.safeSave())

            let previous = (
                ClassroomIdentity.currentUserRecordName, ClassroomIdentity.displayName, ClassroomIdentity.nameWaitingAs
            )
            defer {
                ClassroomIdentity.currentUserRecordName = previous.0
                ClassroomIdentity.displayName = previous.1
                ClassroomIdentity.nameWaitingAs = previous.2
            }
            ClassroomIdentity.currentUserRecordName = "_ana"
            let written = try #require(await ClassroomNames.setMyName("Ana", role: .assistant, in: context).written)
            #expect(written.isNew, "her notebook's row is another classroom's, not hers here")
            #expect(context.safeSave())
            #expect(written.person.objectID.persistentStore == sharedStore)

            let names = ClassroomNames.snapshot(in: context)
            #expect(names.guideName == "Danny")
            #expect(names.name(forRecordName: "_ana") == "Ana")
            #expect(ClassroomNames.guideName(in: context) == "Danny")
            #expect(ownNotebook.displayName == "Ms. A")
        }

        @Test("Only the classroom share's children are on the roll, and every mark goes to the shared store")
        func classroomOnly() throws {
            let context = try AssistantTestSupport.splitContext()
            let shared = try AssistantTestSupport.store(CoreDataStack.sharedConfiguration, in: context)
            let privateStore = try AssistantTestSupport.store(CoreDataStack.privateConfiguration, in: context)
            for first in ["Ari", "Maya"] {
                context.assign(AssistantTestSupport.student(first, "Cedar", in: context), to: shared)
            }
            // A child from a notebook of her own on the same Apple Account.
            context.assign(AssistantTestSupport.student("Zev", "Oak", in: context), to: privateStore)
            #expect(context.safeSave())

            let model = AssistantAttendanceViewModel(
                context: context, container: nil, date: Date(), defaults: AssistantTestSupport.makeDefaults()
            )
            model.load()
            #expect(model.rows.map(\.student.firstName) == ["Ari", "Maya"])

            model.tap(try #require(model.rows.first))
            #expect(model.beginLate() == 1)
            let records = context.safeFetch(CDFetchRequest(CDAttendanceRecord.self))
            #expect(records.count == 2)
            #expect(records.allSatisfy { $0.objectID.persistentStore == shared })
        }
    }
}

// MARK: - #6 Days off, locks and records from the classroom share only

extension AssistantIdentitySuites {

    @Suite("Assistant grid on two stores")
    @MainActor
    struct AssistantSplitStoreGridTests {

        private func grid(_ context: NSManagedObjectContext, on day: Date) -> AssistantAttendanceViewModel {
            let model = AssistantAttendanceViewModel(
                context: context, container: nil, date: day, defaults: AssistantTestSupport.makeDefaults(),
                now: { day.addingTimeInterval(9 * 3_600) }
            )
            model.load()
            return model
        }

        @Test("A notebook of her own on the same Apple Account doesn't lock, close or mark the class's day")
        func privateStoreStaysOut() throws {
            let context = try AssistantTestSupport.splitContext()
            let shared = try AssistantTestSupport.store(CoreDataStack.sharedConfiguration, in: context)
            let mine = try AssistantTestSupport.store(CoreDataStack.privateConfiguration, in: context)
            let wednesday = try AssistantTestSupport.day("2031-01-08")
            let ari = AssistantTestSupport.student("Ari", "Cedar", in: context)
            context.assign(ari, to: shared)

            // Her own notebook's lock, day off, and a mark for the same child id.
            let lock = CDAttendanceDayLock(context: context)
            lock.date = wednesday
            context.assign(lock, to: mine)
            let holiday = CDNonSchoolDay(context: context)
            holiday.date = wednesday
            holiday.reason = "Her own day off"
            context.assign(holiday, to: mine)
            let own = CDAttendanceRecord(context: context)
            own.studentID = try #require(ari.id?.uuidString)
            own.date = wednesday
            own.status = .absent
            own.absenceReasonRaw = AttendanceDeduplication.automaticAbsenceRaw
            context.assign(own, to: mine)
            #expect(context.safeSave())

            let model = grid(context, on: wednesday)
            #expect(model.dayOff == nil)
            #expect(!model.isLocked && model.canMark)
            #expect(model.rows.first?.status == .unmarked)
            #expect(model.phase == .arrival)

            // Her mark goes to the share, and two looks before a save find one record.
            let store = CDAttendanceStore(context: context, role: .assistant)
            let first = try #require(try store.ensureRecord(for: ari, on: wednesday))
            #expect(try store.ensureRecord(for: ari, on: wednesday) === first)
            #expect(first.objectID.persistentStore == shared)
        }

        @Test("The class's own day off and lock still show")
        func sharedStoreCounts() throws {
            let context = try AssistantTestSupport.splitContext()
            let shared = try AssistantTestSupport.store(CoreDataStack.sharedConfiguration, in: context)
            let thursday = try AssistantTestSupport.day("2031-01-09")
            context.assign(AssistantTestSupport.student("Ari", "Cedar", in: context), to: shared)
            let holiday = CDNonSchoolDay(context: context)
            holiday.date = thursday
            holiday.reason = "Staff day"
            context.assign(holiday, to: shared)
            let lock = CDAttendanceDayLock(context: context)
            lock.date = thursday
            context.assign(lock, to: shared)
            #expect(context.safeSave())

            let model = grid(context, on: thursday)
            #expect(model.dayOff == .holiday("Staff day"))
            #expect(model.isLocked)
        }
    }
}
