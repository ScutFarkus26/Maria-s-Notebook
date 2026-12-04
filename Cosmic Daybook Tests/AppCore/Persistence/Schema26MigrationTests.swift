import Foundation
import CoreData
import Testing
@testable import CosmicDaybook

// MARK: - Schema 26: a schema-25 notebook opens with every record
//
// Schema 26 (plan "Library essentials", Step 3) adds three private entities,
// `Strand`, `StrandPick` and `ParshaConnection`, and two lesson attributes,
// `strandID` and `isTeacherNote`, plus the lesson's to-many
// `parshaConnections` (inverse of the connection's `lesson`). A notebook
// written by main's schema-25 build opens with all of them the way
// `CoreDataStack` opens it (`prepareStoresForLoad`, then lightweight
// migration), in both stores, keeping every record.
//
// The schema-25 model is the bundle's with those taken out
// (`Schema26Additions.strip`), in the app's two configurations. Its digest is
// the one main recorded for schema 25, so the stand-in is that model, entity
// for entity. Records are made and read through KVC: both models are loaded
// here, so the `CD…` classes' own entity lookup is ambiguous.

/// What schema 26 added to the model, and the model without it.
enum Schema26Additions {
    static let entities: Set<String> = ["Strand", "StrandPick", "ParshaConnection"]
    static let properties: [String: Set<String>] = [
        "Lesson": ["strandID", "isTeacherNote", "parshaConnections"]
    ]

    /// `model` (a copy, not yet in use) without schema 26's entities and
    /// properties, nor any later schema's.
    static func strip(_ model: NSManagedObjectModel) {
        Schema27Additions.strip(model)
        model.entities = model.entities.filter { !entities.contains($0.name ?? "") }
        for entity in model.entities {
            guard let added = properties[entity.name ?? ""] else { continue }
            entity.properties = entity.properties.filter { !added.contains($0.name) }
        }
    }
}

@Suite("Schema 26 migration", .serialized)
@MainActor
struct Schema26MigrationTests {

    /// `CoreDataStack.modelSchemaDigest` of main's schema-25 model.
    private static let schema25Digest = "689cb6eb8d2f90bf76673b5f8c9164d910efa4129e5f7d936e3802672f9ac002"

    private let lessonID = UUID()
    private let parshaLessonID = UUID()
    private let studentID = UUID()

    private struct TwoStores {
        let directory: URL
        var privateURL: URL { directory.appendingPathComponent("private.sqlite") }
        var sharedURL: URL { directory.appendingPathComponent("shared.sqlite") }
        var urls: [URL] { [privateURL, sharedURL] }
    }

    // MARK: - Fixtures

    /// The model as schema 25 had it, with the app's two configurations.
    private func schema25Model() throws -> NSManagedObjectModel {
        let url = try #require(Bundle.main.url(forResource: CoreDataStack.modelName, withExtension: "momd"))
        let loaded = try #require(NSManagedObjectModel(contentsOf: url))
        let model = try #require(loaded.copy() as? NSManagedObjectModel)
        Schema26Additions.strip(model)
        let shared = model.entities.filter { CoreDataStack.sharedEntityNames.contains($0.name ?? "") }
        let privateOnly = model.entities.filter { CoreDataStack.privateEntityNames.contains($0.name ?? "") }
        model.setEntities(shared, forConfigurationName: CoreDataStack.sharedConfiguration)
        model.setEntities(privateOnly + shared, forConfigurationName: CoreDataStack.privateConfiguration)
        return model
    }

    private func makeDirectory() throws -> TwoStores {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("schema-26-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return TwoStores(directory: directory)
    }

    private func container(_ model: NSManagedObjectModel, stores: TwoStores) -> NSPersistentContainer {
        let container = NSPersistentContainer(name: CoreDataStack.modelName, managedObjectModel: model)
        let privateDescription = CoreDataStack.makeStoreDescription(
            url: stores.privateURL, configuration: CoreDataStack.privateConfiguration
        )
        let sharedDescription = CoreDataStack.makeStoreDescription(
            url: stores.sharedURL, configuration: CoreDataStack.sharedConfiguration
        )
        CoreDataStack.enableHistoryTracking(privateDescription)
        CoreDataStack.enableHistoryTracking(sharedDescription)
        container.persistentStoreDescriptions = [privateDescription, sharedDescription]
        return container
    }

    private func load(_ container: NSPersistentContainer) throws {
        var loadError: Error?
        container.loadPersistentStores { _, error in
            if let error { loadError = error }
        }
        if let loadError { throw loadError }
    }

    private func store(_ configuration: String, of container: NSPersistentContainer) throws -> NSPersistentStore {
        try #require(container.persistentStoreCoordinator.persistentStores.first {
            $0.configurationName == configuration
        })
    }

    private func insert(
        _ entity: String, _ values: [String: Any], into context: NSManagedObjectContext, store: NSPersistentStore
    ) {
        let row = NSEntityDescription.insertNewObject(forEntityName: entity, into: context)
        for (key, value) in values { row.setValue(value, forKey: key) }
        context.assign(row, to: store)
    }

    private func fetchOne(_ entity: String, id: UUID, in context: NSManagedObjectContext) throws -> NSManagedObject? {
        let request = NSFetchRequest<NSManagedObject>(entityName: entity)
        request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
        return try context.fetch(request).first
    }

    private static func stamp(at url: URL) throws -> Int? {
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: url)
        return metadata[CoreDataStack.schemaVersionMetadataKey] as? Int
    }

    /// Both stores as main's schema-25 build left them: a child in each, two
    /// lessons in the private store (one in a strand, one tied to a parsha),
    /// every store stamped 25.
    private func seedSchema25Stores(_ stores: TwoStores) throws {
        try autoreleasepool {
            let old = container(try schema25Model(), stores: stores)
            try load(old)
            let context = old.viewContext
            let privateStore = try store(CoreDataStack.privateConfiguration, of: old)
            let sharedStore = try store(CoreDataStack.sharedConfiguration, of: old)
            insert("Lesson", [
                "id": lessonID, "name": "Long division", "area": "Math", "sequence": "Operations"
            ], into: context, store: privateStore)
            insert("Lesson", [
                "id": parshaLessonID, "name": "The flood", "area": "History", "parshaKey": "noach"
            ], into: context, store: privateStore)
            insert("Student", ["id": studentID, "firstName": "Ada"], into: context, store: sharedStore)
            let coordinator = old.persistentStoreCoordinator
            for store in coordinator.persistentStores {
                var metadata = coordinator.metadata(for: store)
                metadata[CoreDataStack.schemaVersionMetadataKey] = 25
                coordinator.setMetadata(metadata, for: store)
            }
            try context.save()
            for store in coordinator.persistentStores {
                try coordinator.remove(store)
            }
        }
    }

    /// `stores` opened with the current model as `CoreDataStack.init` opens
    /// them: both are seen to need migrating and copied first, then migrated
    /// on load and stamped.
    private func openMigrated(_ stores: TwoStores) throws -> NSPersistentContainer {
        let model = try CoreDataStack.sharedModel()
        let new = container(model, stores: stores)
        for description in new.persistentStoreDescriptions {
            let url = try #require(description.url)
            let migrating = CoreDataStack.storeNeedsMigration(
                storeURL: url, configuration: description.configuration, model: model
            )
            #expect(migrating, "\(url.lastPathComponent) isn't seen to need migrating")
        }
        let copies = try CoreDataStack.prepareStoresForLoad(container: new, model: model)
        #expect(Set(copies.keys) == Set(stores.urls))
        try load(new)
        CoreDataStack.restampSchemaVersion(in: new)
        return new
    }

    // MARK: - Tests

    @Test("The stand-in is main's schema-25 model, and schema 26 routes its three entities to the private store")
    func standInIsSchema25() throws {
        #expect(CoreDataStack.modelSchemaDigest(try schema25Model()) == Self.schema25Digest)
        let model = try CoreDataStack.sharedModel()
        #expect(CoreDataStack.modelSchemaDigest(model) != Self.schema25Digest)
        let privateNames = Set(model.entities(forConfigurationName: CoreDataStack.privateConfiguration)?
            .compactMap(\.name) ?? [])
        let sharedNames = Set(model.entities(forConfigurationName: CoreDataStack.sharedConfiguration)?
            .compactMap(\.name) ?? [])
        for name in Schema26Additions.entities.sorted() {
            #expect(privateNames.contains(name), "\(name) isn't in the private store")
            #expect(!sharedNames.contains(name), "\(name) is in the classroom share")
            let entity = try #require(model.entitiesByName[name])
            #expect(entity.uniquenessConstraints.isEmpty, "\(name) has a unique constraint")
            for (key, property) in entity.propertiesByName {
                if let attribute = property as? NSAttributeDescription {
                    #expect(
                        attribute.isOptional || attribute.defaultValue != nil,
                        "\(name).\(key) is neither optional nor defaulted"
                    )
                } else {
                    #expect(property.isOptional, "\(name).\(key) is a required relationship")
                }
            }
        }
        let lesson = try #require(model.entitiesByName["Lesson"])
        let connections = try #require(lesson.relationshipsByName["parshaConnections"])
        #expect(connections.isToMany && connections.isOptional && connections.deleteRule == .nullifyDeleteRule)
        #expect(connections.inverseRelationship?.name == "lesson")
        #expect(connections.inverseRelationship?.deleteRule == .nullifyDeleteRule)
        #expect(lesson.attributesByName["strandID"]?.isOptional == true)
        #expect(lesson.attributesByName["isTeacherNote"]?.defaultValue as? Bool == false)
    }

    @Test("A schema-25 notebook migrates in both stores, keeps every record, and takes the new fields")
    func schema25StoresMigrate() throws {
        let stores = try makeDirectory()
        let standard = UserDefaults.standard
        let stashedBefore = standard.object(forKey: EnrollmentNoteOwners.defaultsKey)
        defer {
            try? FileManager.default.removeItem(at: stores.directory)
            if let stashedBefore {
                standard.set(stashedBefore, forKey: EnrollmentNoteOwners.defaultsKey)
            } else {
                standard.removeObject(forKey: EnrollmentNoteOwners.defaultsKey)
            }
        }
        try seedSchema25Stores(stores)
        for url in stores.urls {
            #expect(try Self.stamp(at: url) == 25, "\(url.lastPathComponent)")
        }

        let new = try openMigrated(stores)
        let context = new.viewContext

        // Every record kept, the new lesson fields unset.
        let lesson = try #require(try fetchOne("Lesson", id: lessonID, in: context), "the lesson was lost")
        #expect(lesson.value(forKey: "name") as? String == "Long division")
        #expect(lesson.value(forKey: "sequence") as? String == "Operations")
        #expect(lesson.value(forKey: "strandID") == nil)
        #expect(lesson.value(forKey: "isTeacherNote") as? Bool == false)
        #expect((lesson.value(forKey: "parshaConnections") as? Set<NSManagedObject>)?.isEmpty ?? true)
        let parshaLesson = try #require(try fetchOne("Lesson", id: parshaLessonID, in: context))
        #expect(parshaLesson.value(forKey: "parshaKey") as? String == "noach", "the old parsha key is kept")
        let student = try #require(try fetchOne("Student", id: studentID, in: context), "the child was lost")
        #expect(student.value(forKey: "firstName") as? String == "Ada")

        try expectNewFieldsTakeValues(lesson: lesson, parshaLesson: parshaLesson, in: new)

        // Both stores now say schema 26 on disk, so main's schema-25 build
        // refuses them rather than migrating them back.
        for store in new.persistentStoreCoordinator.persistentStores {
            try new.persistentStoreCoordinator.remove(store)
        }
        for url in stores.urls {
            #expect(try Self.stamp(at: url) == CoreDataStack.currentSchemaVersion, "\(url.lastPathComponent)")
        }
        #expect(CoreDataStack.currentSchemaVersion >= 26)
    }
}

extension Schema26MigrationTests {
    /// The new tables and columns take values, in the private store.
    private func expectNewFieldsTakeValues(
        lesson: NSManagedObject, parshaLesson: NSManagedObject, in new: NSPersistentContainer
    ) throws {
        let context = new.viewContext
        let privateStore = try store(CoreDataStack.privateConfiguration, of: new)
        let strandID = UUID()
        let strand = NSEntityDescription.insertNewObject(forEntityName: "Strand", into: context)
        strand.setValue(strandID, forKey: "id")
        strand.setValue("Operations", forKey: "name")
        strand.setValue("Math", forKey: "area")
        strand.setValue(true, forKey: "wholeClassForNow")
        let pick = NSEntityDescription.insertNewObject(forEntityName: "StrandPick", into: context)
        pick.setValue(UUID(), forKey: "id")
        pick.setValue(studentID.uuidString, forKey: "studentID")
        pick.setValue("math", forKey: "subjectRaw")
        pick.setValue(strandID.uuidString, forKey: "strandID")
        let connection = NSEntityDescription.insertNewObject(forEntityName: "ParshaConnection", into: context)
        connection.setValue(UUID(), forKey: "id")
        connection.setValue("noach", forKey: "key")
        connection.setValue(parshaLesson, forKey: "lesson")
        lesson.setValue(strandID.uuidString, forKey: "strandID")
        lesson.setValue(true, forKey: "isTeacherNote")
        try context.save()
        for row in [strand, pick, connection] {
            #expect(row.objectID.persistentStore == privateStore, "\(row.entity.name ?? "") isn't private")
        }

        context.refreshAllObjects()
        let reread = try #require(try fetchOne("Lesson", id: lessonID, in: context))
        #expect(reread.value(forKey: "strandID") as? String == strandID.uuidString)
        #expect(reread.value(forKey: "isTeacherNote") as? Bool == true)
        let tied = try #require(try fetchOne("Lesson", id: parshaLessonID, in: context))
        let tiedTo = (tied.value(forKey: "parshaConnections") as? Set<NSManagedObject>) ?? []
        #expect(tiedTo.compactMap { $0.value(forKey: "key") as? String } == ["noach"])
        #expect(tiedTo.first?.value(forKey: "kind") as? String == "parsha", "the kind defaults to parsha")
    }
}
