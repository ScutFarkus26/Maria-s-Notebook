import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Schema 29 through the backup (format 51, plan "Work page"): a lesson's
/// nickname and practice line. Set, they are written and restore as set, over
/// a lesson already here without a second copy; unset, they are left out. A
/// format-50 backup leaves the lesson's own.
@Suite("Backup: schema 29's lesson nickname and practice line (format 51)", .serialized)
@MainActor
struct BackupSchema29Tests {
    let namedID = UUID()
    let plainID = UUID()

    @discardableResult
    private func lesson(
        _ id: UUID, nickname: String?, line: String?, into context: NSManagedObjectContext
    ) -> NSManagedObject {
        var values: [String: Any] = ["id": id, "name": "Racks and Tubes", "area": "Math", "sequence": "Division"]
        if let nickname { values["nickname"] = nickname }
        if let line { values["practiceLine"] = line }
        return BackupSchema25Tests.insert("Lesson", values, into: context)
    }

    private static func value(_ key: String, _ id: UUID, in context: NSManagedObjectContext) throws -> String? {
        try BackupSchema25Tests.record("Lesson", id, in: context).value(forKey: key) as? String
    }

    @Test("A nickname and practice line are written when set and restore as set, with no second copy")
    func roundTrip() async throws {
        let source = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        lesson(namedID, nickname: "Racks and tubes", line: "do a problem and write down what you used.", into: source)
        lesson(plainID, nickname: nil, line: nil, into: source)
        #expect(CoreDataTestHelpers.save(source), "Fixture save failed")
        let bodies = try BackupGoldenOutputTests.export(source)
        let body = bodies["private/Lesson"]
        #expect(try BackupSchema25Tests.row(namedID, in: body)["nickname"] as? String == "Racks and tubes")
        #expect(try BackupSchema25Tests.row(plainID, in: body)["nickname"] == nil)

        let target = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        lesson(namedID, nickname: "Old name", line: nil, into: target)
        #expect(CoreDataTestHelpers.save(target), "Target save failed")
        try await BackupSchema25Tests.merge(bodies, formatVersion: BackupWriter.formatVersion, into: target)
        try await BackupSchema25Tests.merge(bodies, formatVersion: BackupWriter.formatVersion, into: target)
        #expect(try Self.value("nickname", namedID, in: target) == "Racks and tubes")
        #expect(try Self.value("practiceLine", namedID, in: target) == "do a problem and write down what you used.")
        #expect(try Self.value("nickname", plainID, in: target) == nil)
        #expect(try target.count(for: NSFetchRequest<NSManagedObject>(entityName: "Lesson")) == 2)
    }

    @Test("A format-50 backup leaves a lesson's own nickname")
    func format50KeepsLessonsOwn() async throws {
        let source = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        lesson(namedID, nickname: nil, line: nil, into: source)
        #expect(CoreDataTestHelpers.save(source), "Fixture save failed")
        let bodies = try BackupGoldenOutputTests.export(source)

        let target = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        lesson(namedID, nickname: "Racks and tubes", line: nil, into: target)
        #expect(CoreDataTestHelpers.save(target), "Target save failed")

        try await BackupSchema25Tests.merge(bodies, formatVersion: 50, into: target)
        #expect(try Self.value("nickname", namedID, in: target) == "Racks and tubes", "format 50 never knew it")

        // Not vacuous: the same row under a format-51 header says there is none.
        try await BackupSchema25Tests.merge(bodies, formatVersion: BackupWriter.formatVersion, into: target)
        #expect(try Self.value("nickname", namedID, in: target) == nil)
    }
}
