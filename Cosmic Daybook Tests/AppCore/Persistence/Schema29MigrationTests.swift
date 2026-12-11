import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

// Schema 29 (plan "Work page") adds two optional fields on the private
// `Lesson`: `nickname` and `practiceLine`, the words the printed work list
// reads. A notebook a schema-28 build left must open with the current model
// as `CoreDataStack` opens it, keeping every lesson, with neither field set.
//
// The schema-28 model is the bundle's with those fields taken out
// (`Schema29Additions`); its digest is the one recorded for schema 28.

/// What schema 29 added, so the older schemas' stand-ins can be made from
/// the bundle's model.
enum Schema29Additions {
    static let properties: [String: Set<String>] = ["Lesson": ["nickname", "practiceLine"]]

    /// `model` (a copy, not yet in use) without schema 29's fields.
    static func strip(_ model: NSManagedObjectModel) {
        for entity in model.entities {
            guard let added = properties[entity.name ?? ""] else { continue }
            entity.properties = entity.properties.filter { !added.contains($0.name) }
        }
    }
}

@Suite("Schema 29 migration", .serialized)
@MainActor
struct Schema29MigrationTests {

    /// `CoreDataStack.modelSchemaDigest` of the schema-28 model.
    private static let schema28Digest = "b58f677d4052cd579411e5330abedd239a5a465a3a79ca85936ad9779574a252"

    private let lessonID = UUID()

    private func schema28Model() throws -> NSManagedObjectModel {
        let url = try #require(Bundle.main.url(forResource: CoreDataStack.modelName, withExtension: "momd"))
        let loaded = try #require(NSManagedObjectModel(contentsOf: url))
        let model = try #require(loaded.copy() as? NSManagedObjectModel)
        Schema29Additions.strip(model)
        let shared = model.entities.filter { CoreDataStack.sharedEntityNames.contains($0.name ?? "") }
        let privateOnly = model.entities.filter { CoreDataStack.privateEntityNames.contains($0.name ?? "") }
        model.setEntities(shared, forConfigurationName: CoreDataStack.sharedConfiguration)
        model.setEntities(privateOnly + shared, forConfigurationName: CoreDataStack.privateConfiguration)
        return model
    }

    private func container(_ model: NSManagedObjectModel, url: URL) -> NSPersistentContainer {
        let container = NSPersistentContainer(name: CoreDataStack.modelName, managedObjectModel: model)
        let description = CoreDataStack.makeStoreDescription(
            url: url, configuration: CoreDataStack.privateConfiguration
        )
        CoreDataStack.enableHistoryTracking(description)
        container.persistentStoreDescriptions = [description]
        return container
    }

    private func load(_ container: NSPersistentContainer) throws {
        var loadError: Error?
        container.loadPersistentStores { _, error in
            if let error { loadError = error }
        }
        if let loadError { throw loadError }
    }

    private func lesson(in context: NSManagedObjectContext) throws -> NSManagedObject? {
        let request = NSFetchRequest<NSManagedObject>(entityName: "Lesson")
        request.predicate = NSPredicate(format: "id == %@", lessonID as CVarArg)
        return try context.fetch(request).first
    }

    @Test("The stand-in is the schema-28 model, and both fields are optional strings on the private Lesson")
    func standInIsSchema28() throws {
        #expect(CoreDataStack.modelSchemaDigest(try schema28Model()) == Self.schema28Digest)
        let model = try CoreDataStack.sharedModel()
        let sharedNames = Set(model.entities(forConfigurationName: CoreDataStack.sharedConfiguration)?
            .compactMap(\.name) ?? [])
        #expect(!sharedNames.contains("Lesson"))
        for name in ["nickname", "practiceLine"] {
            let field = try #require(model.entitiesByName["Lesson"]?.attributesByName[name])
            #expect(field.isOptional)
            #expect(field.defaultValue == nil)
            #expect(field.attributeType == .stringAttributeType)
        }
    }

    @Test("A schema-28 notebook migrates, keeps its lessons with no nickname, and takes one")
    func schema28StoreMigrates() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("schema-29-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("private.sqlite")
        defer { try? FileManager.default.removeItem(at: directory) }

        try autoreleasepool {
            let old = container(try schema28Model(), url: url)
            try load(old)
            let context = old.viewContext
            let lesson = NSEntityDescription.insertNewObject(forEntityName: "Lesson", into: context)
            lesson.setValue(lessonID, forKey: "id")
            lesson.setValue("Racks and Tubes", forKey: "name")
            try context.save()
            let coordinator = old.persistentStoreCoordinator
            for store in coordinator.persistentStores { try coordinator.remove(store) }
        }

        let model = try CoreDataStack.sharedModel()
        let new = container(model, url: url)
        _ = try CoreDataStack.prepareStoresForLoad(container: new, model: model)
        try load(new)
        let context = new.viewContext

        let kept = try #require(try lesson(in: context), "the lesson was lost")
        #expect(kept.value(forKey: "name") as? String == "Racks and Tubes")
        #expect(kept.value(forKey: "nickname") == nil)
        #expect(kept.value(forKey: "practiceLine") == nil)

        kept.setValue("Racks and tubes", forKey: "nickname")
        try context.save()
        context.refreshAllObjects()
        #expect(try lesson(in: context)?.value(forKey: "nickname") as? String == "Racks and tubes")
        for store in new.persistentStoreCoordinator.persistentStores {
            try new.persistentStoreCoordinator.remove(store)
        }
        #expect(CoreDataStack.currentSchemaVersion >= 29)
    }
}
