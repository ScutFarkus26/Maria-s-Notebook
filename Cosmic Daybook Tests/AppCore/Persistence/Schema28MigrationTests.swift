import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

// Schema 28 (plan "Meeting rhythm and work chart") adds one field on the
// shared `Student`: `meetingRhythmDays`, how often the guide meets her (nil
// is the default, 0 is Off). A notebook main's schema-27 build left must open
// with the current model as `CoreDataStack` opens it, in both stores, keeping
// every child, with no rhythm set on any of them.
//
// The schema-27 model is the bundle's with that field taken out
// (`Schema28Additions`); its digest is the one recorded for schema 27.

/// What schema 28 added, so the older schemas' stand-ins can be made from
/// the bundle's model.
enum Schema28Additions {
    static let properties: [String: Set<String>] = ["Student": ["meetingRhythmDays"]]

    /// `model` (a copy, not yet in use) without schema 28's field, nor any
    /// later schema's.
    static func strip(_ model: NSManagedObjectModel) {
        Schema29Additions.strip(model)
        for entity in model.entities {
            guard let added = properties[entity.name ?? ""] else { continue }
            entity.properties = entity.properties.filter { !added.contains($0.name) }
        }
    }
}

@Suite("Schema 28 migration", .serialized)
@MainActor
struct Schema28MigrationTests {

    /// `CoreDataStack.modelSchemaDigest` of the schema-27 model.
    private static let schema27Digest = "137bc1f1b16760661024e37aaaac5744cb14d7379fa1119dbaf31b9fd0143cd0"

    private let childID = UUID()

    private struct TwoStores {
        let directory: URL
        var privateURL: URL { directory.appendingPathComponent("private.sqlite") }
        var sharedURL: URL { directory.appendingPathComponent("shared.sqlite") }
        var urls: [URL] { [privateURL, sharedURL] }
    }

    private func schema27Model() throws -> NSManagedObjectModel {
        let url = try #require(Bundle.main.url(forResource: CoreDataStack.modelName, withExtension: "momd"))
        let loaded = try #require(NSManagedObjectModel(contentsOf: url))
        let model = try #require(loaded.copy() as? NSManagedObjectModel)
        Schema28Additions.strip(model)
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

    private func sharedStore(of container: NSPersistentContainer) throws -> NSPersistentStore {
        try #require(container.persistentStoreCoordinator.persistentStores.first {
            $0.configurationName == CoreDataStack.sharedConfiguration
        })
    }

    private static func stamp(at url: URL) throws -> Int? {
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: url)
        return metadata[CoreDataStack.schemaVersionMetadataKey] as? Int
    }

    private func child(in context: NSManagedObjectContext) throws -> NSManagedObject? {
        let request = NSFetchRequest<NSManagedObject>(entityName: "Student")
        request.predicate = NSPredicate(format: "id == %@", childID as CVarArg)
        return try context.fetch(request).first
    }

    @Test("The stand-in is the schema-27 model, and the rhythm is an optional field on the shared Student")
    func standInIsSchema27() throws {
        #expect(CoreDataStack.modelSchemaDigest(try schema27Model()) == Self.schema27Digest)
        let model = try CoreDataStack.sharedModel()
        let sharedNames = Set(model.entities(forConfigurationName: CoreDataStack.sharedConfiguration)?
            .compactMap(\.name) ?? [])
        #expect(sharedNames.contains("Student"))
        let rhythm = try #require(model.entitiesByName["Student"]?.attributesByName["meetingRhythmDays"])
        #expect(rhythm.isOptional)
        #expect(rhythm.defaultValue == nil, "no value is the default rhythm")
        #expect(rhythm.attributeType == .integer16AttributeType)
    }

    @Test("A schema-27 notebook migrates in both stores, keeps its children with no rhythm, and takes one")
    func schema27StoresMigrate() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("schema-28-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let stores = TwoStores(directory: directory)
        defer { try? FileManager.default.removeItem(at: directory) }

        try autoreleasepool {
            let old = container(try schema27Model(), stores: stores)
            try load(old)
            let context = old.viewContext
            let student = NSEntityDescription.insertNewObject(forEntityName: "Student", into: context)
            student.setValue(childID, forKey: "id")
            student.setValue("Ava", forKey: "firstName")
            student.setValue("Stone", forKey: "lastName")
            context.assign(student, to: try sharedStore(of: old))
            let coordinator = old.persistentStoreCoordinator
            for store in coordinator.persistentStores {
                var metadata = coordinator.metadata(for: store)
                metadata[CoreDataStack.schemaVersionMetadataKey] = 27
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

        let kept = try #require(try child(in: context), "the child was lost")
        #expect(kept.value(forKey: "firstName") as? String == "Ava", "old data still reads")
        #expect(kept.value(forKey: "meetingRhythmDays") == nil, "no rhythm set: the default")
        #expect(kept.objectID.persistentStore == (try sharedStore(of: new)))

        kept.setValue(NSNumber(value: 0), forKey: "meetingRhythmDays")
        try context.save()
        context.refreshAllObjects()
        #expect((try child(in: context)?.value(forKey: "meetingRhythmDays") as? NSNumber)?.intValue == 0)

        for store in new.persistentStoreCoordinator.persistentStores {
            try new.persistentStoreCoordinator.remove(store)
        }
        for url in stores.urls {
            #expect(try Self.stamp(at: url) == CoreDataStack.currentSchemaVersion, "\(url.lastPathComponent)")
        }
        #expect(CoreDataStack.currentSchemaVersion >= 28)
    }
}
