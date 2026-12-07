import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Schema 28 through the backup (format 50, plan "Meeting rhythm and work
/// chart"): each child's meeting rhythm. A set rhythm (Off included) is
/// written and restores as set, into a new store and over a child already
/// here (an upsert: no second copy); the default is left out. A format-49
/// backup leaves the child's own rhythm; a format-50 row without one is the
/// default.
@Suite("Backup: schema 28's meeting rhythm (format 50)", .serialized)
@MainActor
struct BackupSchema28Tests {
    let offID = UUID()
    let threeWeeksID = UUID()
    let standardID = UUID()

    @discardableResult
    private func child(_ id: UUID, rhythm: Int?, into context: NSManagedObjectContext) -> NSManagedObject {
        var values: [String: Any] = ["id": id, "firstName": "Child", "lastName": id.uuidString.prefix(4).description]
        if let rhythm { values["meetingRhythmDays"] = NSNumber(value: rhythm) }
        return BackupSchema25Tests.insert("Student", values, into: context)
    }

    private func seed(into context: NSManagedObjectContext) {
        child(offID, rhythm: 0, into: context)
        child(threeWeeksID, rhythm: 15, into: context)
        child(standardID, rhythm: nil, into: context)
    }

    private static func rhythm(_ id: UUID, in context: NSManagedObjectContext) throws -> Int? {
        (try BackupSchema25Tests.record("Student", id, in: context).value(forKey: "meetingRhythmDays") as? NSNumber)?
            .intValue
    }

    private func expectValues(in context: NSManagedObjectContext) throws {
        #expect(try Self.rhythm(offID, in: context) == 0, "Off stays Off")
        #expect(try Self.rhythm(threeWeeksID, in: context) == 15)
        #expect(try Self.rhythm(standardID, in: context) == nil, "the default stays the default")
    }

    @Test("A child's rhythm is written when set and restores as set")
    func roundTrip() async throws {
        let source = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        seed(into: source)
        #expect(CoreDataTestHelpers.save(source), "Fixture save failed")
        let bodies = try BackupGoldenOutputTests.export(source)
        let body = bodies["shared/Student"]
        #expect(try BackupSchema25Tests.row(offID, in: body)["meetingRhythmDays"] as? Int == 0)
        #expect(try BackupSchema25Tests.row(threeWeeksID, in: body)["meetingRhythmDays"] as? Int == 15)
        #expect(try BackupSchema25Tests.row(standardID, in: body)["meetingRhythmDays"] == nil)

        let target = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        try await BackupSchema25Tests.merge(bodies, formatVersion: BackupWriter.formatVersion, into: target)
        try expectValues(in: target)
    }

    @Test("A merge restore of format 50, run twice, overwrites what is here and makes no second copy")
    func mergeIsAnUpsert() async throws {
        let source = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        seed(into: source)
        #expect(CoreDataTestHelpers.save(source), "Fixture save failed")
        let bodies = try BackupGoldenOutputTests.export(source)

        let target = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        child(offID, rhythm: 5, into: target)
        child(threeWeeksID, rhythm: nil, into: target)
        child(standardID, rhythm: 20, into: target)
        #expect(CoreDataTestHelpers.save(target), "Target save failed")

        try await BackupSchema25Tests.merge(bodies, formatVersion: BackupWriter.formatVersion, into: target)
        try await BackupSchema25Tests.merge(bodies, formatVersion: BackupWriter.formatVersion, into: target)
        try expectValues(in: target)
        #expect(try target.count(for: NSFetchRequest<NSManagedObject>(entityName: "Student")) == 3)
    }

    @Test("A format-49 backup leaves a child's own rhythm; under a 50 header it is the default")
    func format49KeepsChildsOwn() async throws {
        let source = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        child(offID, rhythm: nil, into: source)
        #expect(CoreDataTestHelpers.save(source), "Fixture save failed")
        let bodies = try BackupGoldenOutputTests.export(source)
        #expect(bodies["shared/Student"]?.contains(#""meetingRhythmDays""#) == false)

        let target = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        child(offID, rhythm: 10, into: target)
        #expect(CoreDataTestHelpers.save(target), "Target save failed")

        try await BackupSchema25Tests.merge(bodies, formatVersion: 49, into: target)
        #expect(try Self.rhythm(offID, in: target) == 10, "a format-49 backup never knew it")

        // Not vacuous: the same row under a format-50 header says it is the default.
        try await BackupSchema25Tests.merge(bodies, formatVersion: BackupWriter.formatVersion, into: target)
        #expect(try Self.rhythm(offID, in: target) == nil)
    }
}
