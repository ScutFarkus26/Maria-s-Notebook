import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

// Schema 27 (plan "Lessons essentials", step 8) adds one private entity,
// `UpNextMark` (Up next's marks, until then only in iCloud key-value
// storage), and `outcome` on `LessonPresentation` (each child's Had it or
// Practising). A notebook main's schema-26 build left must open with the
// current model as `CoreDataStack` opens it, in both stores, keeping every
// record, with no outcome on its older rows.
//
// The schema-26 model is the bundle's with those taken out
// (`Schema27Additions`); its digest is the one recorded for schema 26.

/// What schema 27 added, so the older schemas' stand-ins can be made from
/// the bundle's model.
enum Schema27Additions {
    static let entities: Set<String> = ["UpNextMark"]
    static let properties: [String: Set<String>] = ["LessonPresentation": ["outcome"]]

    /// `model` (a copy, not yet in use) without schema 27's entity and
    /// field, nor any later schema's.
    static func strip(_ model: NSManagedObjectModel) {
        Schema28Additions.strip(model)
        model.entities = model.entities.filter { !entities.contains($0.name ?? "") }
        for entity in model.entities {
            guard let added = properties[entity.name ?? ""] else { continue }
            entity.properties = entity.properties.filter { !added.contains($0.name) }
        }
    }
}

@Suite("Schema 27 migration", .serialized)
@MainActor
struct Schema27MigrationTests {

    /// `CoreDataStack.modelSchemaDigest` of the schema-26 model.
    private static let schema26Digest = "48a44c0cebe131833ff6f6def4e3c1fac06aea4686e07880d75e79a5fdbcce44"

    private let rowID = UUID()

    private struct TwoStores {
        let directory: URL
        var privateURL: URL { directory.appendingPathComponent("private.sqlite") }
        var sharedURL: URL { directory.appendingPathComponent("shared.sqlite") }
        var urls: [URL] { [privateURL, sharedURL] }
    }

    private func schema26Model() throws -> NSManagedObjectModel {
        let url = try #require(Bundle.main.url(forResource: CoreDataStack.modelName, withExtension: "momd"))
        let loaded = try #require(NSManagedObjectModel(contentsOf: url))
        let model = try #require(loaded.copy() as? NSManagedObjectModel)
        Schema27Additions.strip(model)
        let shared = model.entities.filter { CoreDataStack.sharedEntityNames.contains($0.name ?? "") }
        let privateOnly = model.entities.filter { CoreDataStack.privateEntityNames.contains($0.name ?? "") }
        model.setEntities(shared, forConfigurationName: CoreDataStack.sharedConfiguration)
        model.setEntities(privateOnly + shared, forConfigurationName: CoreDataStack.privateConfiguration)
        return model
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

    private func privateStore(of container: NSPersistentContainer) throws -> NSPersistentStore {
        try #require(container.persistentStoreCoordinator.persistentStores.first {
            $0.configurationName == CoreDataStack.privateConfiguration
        })
    }

    private static func stamp(at url: URL) throws -> Int? {
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: url)
        return metadata[CoreDataStack.schemaVersionMetadataKey] as? Int
    }

    private func row(in context: NSManagedObjectContext) throws -> NSManagedObject? {
        let request = NSFetchRequest<NSManagedObject>(entityName: "LessonPresentation")
        request.predicate = NSPredicate(format: "id == %@", rowID as CVarArg)
        return try context.fetch(request).first
    }

    @Test("The stand-in is the schema-26 model, and schema 27 keeps its marks in the private store")
    func standInIsSchema26() throws {
        #expect(CoreDataStack.modelSchemaDigest(try schema26Model()) == Self.schema26Digest)
        let model = try CoreDataStack.sharedModel()
        let privateNames = Set(model.entities(forConfigurationName: CoreDataStack.privateConfiguration)?
            .compactMap(\.name) ?? [])
        let sharedNames = Set(model.entities(forConfigurationName: CoreDataStack.sharedConfiguration)?
            .compactMap(\.name) ?? [])
        #expect(privateNames.contains("UpNextMark"))
        #expect(!sharedNames.contains("UpNextMark"), "Up next's marks aren't the classroom share's")
        let mark = try #require(model.entitiesByName["UpNextMark"])
        #expect(mark.uniquenessConstraints.isEmpty)
        for (key, attribute) in mark.attributesByName {
            #expect(attribute.isOptional || attribute.defaultValue != nil, "UpNextMark.\(key)")
        }
        let outcome = try #require(model.entitiesByName["LessonPresentation"]?.attributesByName["outcome"])
        #expect(outcome.isOptional)
    }

    @Test("A schema-26 notebook migrates in both stores, keeps its rows with no outcome, and takes the new fields")
    func schema26StoresMigrate() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("schema-27-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let stores = TwoStores(directory: directory)
        defer { try? FileManager.default.removeItem(at: directory) }

        try autoreleasepool {
            let old = container(try schema26Model(), stores: stores)
            try load(old)
            let context = old.viewContext
            let row = NSEntityDescription.insertNewObject(forEntityName: "LessonPresentation", into: context)
            row.setValue(rowID, forKey: "id")
            row.setValue(UUID().uuidString, forKey: "studentID")
            row.setValue(UUID().uuidString, forKey: "lessonID")
            row.setValue("practicing", forKey: "stateRaw")
            context.assign(row, to: try privateStore(of: old))
            let coordinator = old.persistentStoreCoordinator
            for store in coordinator.persistentStores {
                var metadata = coordinator.metadata(for: store)
                metadata[CoreDataStack.schemaVersionMetadataKey] = 26
                coordinator.setMetadata(metadata, for: store)
            }
            try context.save()
            for store in coordinator.persistentStores { try coordinator.remove(store) }
        }

        let model = try CoreDataStack.sharedModel()
        let new = container(model, stores: stores)
        for description in new.persistentStoreDescriptions {
            let url = try #require(description.url)
            #expect(CoreDataStack.storeNeedsMigration(
                storeURL: url, configuration: description.configuration, model: model
            ), "\(url.lastPathComponent) isn't seen to need migrating")
        }
        _ = try CoreDataStack.prepareStoresForLoad(container: new, model: model)
        try load(new)
        CoreDataStack.restampSchemaVersion(in: new)
        let context = new.viewContext

        let kept = try #require(try row(in: context), "the row was lost")
        #expect(kept.value(forKey: "stateRaw") as? String == "practicing", "old data still reads")
        #expect(kept.value(forKey: "outcome") == nil)

        kept.setValue("practising", forKey: "outcome")
        let mark = NSEntityDescription.insertNewObject(forEntityName: "UpNextMark", into: context)
        mark.setValue(UUID(), forKey: "id")
        mark.setValue(UpNextLedger.notGivenKey, forKey: "key")
        mark.setValue("plan", forKey: "entry")
        try context.save()
        #expect(mark.objectID.persistentStore == (try privateStore(of: new)))
        context.refreshAllObjects()
        #expect(try row(in: context)?.value(forKey: "outcome") as? String == "practising")

        for store in new.persistentStoreCoordinator.persistentStores {
            try new.persistentStoreCoordinator.remove(store)
        }
        for url in stores.urls {
            #expect(try Self.stamp(at: url) == CoreDataStack.currentSchemaVersion, "\(url.lastPathComponent)")
        }
        #expect(CoreDataStack.currentSchemaVersion >= 27)
    }
}
