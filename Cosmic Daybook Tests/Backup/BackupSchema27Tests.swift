import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Schema 27 through the backup (format 49, plan "Lessons essentials", step
/// 8): each child's outcome on a recorded lesson, and Up next's marks,
/// cleared ones included. Each is written and restores as set, into a new
/// store and over records already here (an upsert: no second copy). A
/// format-48 backup leaves a row's own outcome and makes no marks.
@Suite("Backup: schema 27's outcome and Up next marks (format 49)", .serialized)
@MainActor
struct BackupSchema27Tests {
    let rowID = UUID()
    let liveID = UpNextMarkStore.stableID(key: UpNextLedger.notGivenKey, entry: "plan-1")
    let clearedID = UpNextMarkStore.stableID(key: UpNextLedger.heldKey, entry: "2026-12-01#ava|lesson")
    let copiedID = UpNextMarkStore.stableID(key: UpNextLedger.postponedKey, entry: "2026-12-02#lesson|ava")
    let stamp = Date(timeIntervalSince1970: 1_800_000_000)

    private func seed(into context: NSManagedObjectContext) {
        BackupSchema25Tests.insert("LessonPresentation", [
            "id": rowID, "studentID": UUID().uuidString, "lessonID": UUID().uuidString,
            "stateRaw": "presented", "outcome": "practising"
        ], into: context)
        BackupSchema25Tests.insert("UpNextMark", [
            "id": liveID, "key": UpNextLedger.notGivenKey, "entry": "plan-1", "createdAt": stamp, "modifiedAt": stamp
        ], into: context)
        BackupSchema25Tests.insert("UpNextMark", [
            "id": clearedID, "key": UpNextLedger.heldKey, "entry": "2026-12-01#ava|lesson",
            "createdAt": stamp, "modifiedAt": stamp, "removedAt": stamp
        ], into: context)
        // The launch pass's copy: never stamped, so the guide's own marks win over it.
        BackupSchema25Tests.insert("UpNextMark", [
            "id": copiedID, "key": UpNextLedger.postponedKey, "entry": "2026-12-02#lesson|ava", "createdAt": stamp
        ], into: context)
    }

    private func expectValues(in context: NSManagedObjectContext) throws {
        let row = try BackupSchema25Tests.record("LessonPresentation", rowID, in: context)
        #expect(row.value(forKey: "outcome") as? String == "practising")
        let live = try #require(try BackupSchema25Tests.record("UpNextMark", liveID, in: context) as? CDUpNextMark)
        #expect(live.key == UpNextLedger.notGivenKey)
        #expect(live.entry == "plan-1")
        #expect(live.removedAt == nil)
        #expect(live.modifiedAt == stamp)
        let cleared = try #require(try BackupSchema25Tests.record("UpNextMark", clearedID, in: context) as? CDUpNextMark)
        #expect(cleared.removedAt == stamp, "a cleared mark stays cleared")
        let copied = try #require(try BackupSchema25Tests.record("UpNextMark", copiedID, in: context) as? CDUpNextMark)
        #expect(copied.modifiedAt == nil, "a copy stays unstamped, so it never outranks a cleared mark")
        #expect(copied.removedAt == nil)
    }

    private static func count(_ entity: String, in context: NSManagedObjectContext) throws -> Int {
        try context.count(for: NSFetchRequest<NSManagedObject>(entityName: entity))
    }

    @Test("A child's outcome and Up next's marks are written and restore as set")
    func roundTrip() async throws {
        let source = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        seed(into: source)
        #expect(CoreDataTestHelpers.save(source), "Fixture save failed")
        let bodies = try BackupGoldenOutputTests.export(source)
        let row = try BackupSchema25Tests.row(rowID, in: bodies["private/LessonPresentation"])
        #expect(row["outcome"] as? String == "practising")
        #expect(try BackupSchema25Tests.row(clearedID, in: bodies["private/UpNextMark"])["removedAt"] != nil)

        let target = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        try await BackupSchema25Tests.merge(bodies, formatVersion: BackupWriter.formatVersion, into: target)
        #expect(!target.hasChanges)
        try expectValues(in: target)
    }

    @Test("A merge restore of format 49, run twice, overwrites what is here and makes no second copy")
    func mergeIsAnUpsert() async throws {
        let source = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        seed(into: source)
        #expect(CoreDataTestHelpers.save(source), "Fixture save failed")
        let bodies = try BackupGoldenOutputTests.export(source)

        let target = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        seed(into: target)
        try BackupSchema25Tests.record("LessonPresentation", rowID, in: target).setValue("hadIt", forKey: "outcome")
        try BackupSchema25Tests.record("UpNextMark", clearedID, in: target).setValue(nil, forKey: "removedAt")
        #expect(CoreDataTestHelpers.save(target), "Target save failed")

        try await BackupSchema25Tests.merge(bodies, formatVersion: BackupWriter.formatVersion, into: target)
        try await BackupSchema25Tests.merge(bodies, formatVersion: BackupWriter.formatVersion, into: target)
        try expectValues(in: target)
        #expect(try Self.count("LessonPresentation", in: target) == 1)
        #expect(try Self.count("UpNextMark", in: target) == 3)
    }

    @Test("A format-48 backup makes no marks and leaves a row's own outcome; under a 49 header it clears it")
    func format48KeepsRowsOwn() async throws {
        let source = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        BackupSchema25Tests.insert("LessonPresentation", [
            "id": rowID, "studentID": UUID().uuidString, "lessonID": UUID().uuidString, "stateRaw": "presented"
        ], into: source)
        #expect(CoreDataTestHelpers.save(source), "Fixture save failed")
        var bodies = try BackupGoldenOutputTests.export(source)
        bodies["private/UpNextMark"] = nil
        let lines = BackupSchema25Tests.rows(try #require(bodies["private/LessonPresentation"]), dropping: ["outcome"])
        bodies["private/LessonPresentation"] = lines.joined(separator: "\n")
        #expect(bodies["private/LessonPresentation"]?.contains(#""outcome""#) == false)

        let target = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        let here = BackupSchema25Tests.insert("LessonPresentation", [
            "id": rowID, "studentID": UUID().uuidString, "lessonID": UUID().uuidString,
            "stateRaw": "presented", "outcome": "practising"
        ], into: target)
        #expect(CoreDataTestHelpers.save(target), "Target save failed")

        try await BackupSchema25Tests.merge(bodies, formatVersion: 48, into: target)
        #expect(here.value(forKey: "outcome") as? String == "practising", "a format-48 backup never knew it")
        #expect(try Self.count("UpNextMark", in: target) == 0)

        // Not vacuous: the same rows under a format-49 header say there is none.
        try await BackupSchema25Tests.merge(bodies, formatVersion: BackupWriter.formatVersion, into: target)
        #expect(here.value(forKey: "outcome") == nil)
    }
}
