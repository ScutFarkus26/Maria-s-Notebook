import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Schema 26's types and fields through the backup (format 48, plan "Library
/// essentials", Step 3): the library's strands, each child's current Up next
/// strands, the lessons' parsha connections, and a lesson's strand and
/// "note for you" flag.
///
/// Each is written and restores as set, into a new store and over records
/// already here (an upsert: no second copy). A format-47 backup
/// (`BackupGolden-v47.json`: the golden reference as this branch wrote it at
/// format 47) restores with no strands, which the launch pass rebuilds, and
/// merged over lessons that have a strand and the flag leaves both as they
/// were.
@Suite("Backup: schema 26's strands and fields (format 48)", .serialized)
@MainActor
struct BackupSchema26Tests {
    final class BundleToken {}

    let lessonID = UUID()
    let strandID = UUID()
    let needsStrandID = UUID()
    let pickID = UUID()
    let connectionID = UUID()
    let studentID = UUID()

    // MARK: - Fixtures

    /// A lesson in a strand, marked as a note; its strand (whole class for
    /// now, in order, needing another strand first); a child's pick of it;
    /// and the lesson's tie to a chag.
    private func seedSchema26Records(into context: NSManagedObjectContext) {
        let lesson = BackupSchema25Tests.insert("Lesson", [
            "id": lessonID, "name": "Long division", "area": "Math", "sequence": "Operations",
            "strandID": strandID.uuidString, "isTeacherNote": true
        ], into: context)
        BackupSchema25Tests.insert("Strand", [
            "id": strandID, "name": "Operations", "area": "Math", "orderIndex": Int64(3),
            "wholeClassForNow": true, "upNextModeRaw": "inOrder", "needsStrandID": needsStrandID.uuidString
        ], into: context)
        BackupSchema25Tests.insert("StrandPick", [
            "id": pickID, "studentID": studentID.uuidString, "subjectRaw": "math",
            "strandID": strandID.uuidString, "orderIndex": Int64(1)
        ], into: context)
        BackupSchema25Tests.insert("ParshaConnection", [
            "id": connectionID, "key": "chanukah", "kind": "chag", "note": "Bring it in on the third night",
            "lesson": lesson
        ], into: context)
    }

    /// Every field reads back as `seedSchema26Records` set it.
    private func expectSchema26Values(in context: NSManagedObjectContext) throws {
        let lesson = try #require(try BackupSchema25Tests.record("Lesson", lessonID, in: context) as? CDLesson)
        #expect(lesson.strandID == strandID.uuidString)
        #expect(lesson.isTeacherNote)
        let strand = try #require(try BackupSchema25Tests.record("Strand", strandID, in: context) as? CDStrand)
        #expect(strand.name == "Operations")
        #expect(strand.area == "Math")
        #expect(strand.orderIndex == 3)
        #expect(strand.wholeClassForNow)
        #expect(strand.upNextModeRaw == "inOrder")
        #expect(strand.needsStrandID == needsStrandID.uuidString)
        let pick = try #require(try BackupSchema25Tests.record("StrandPick", pickID, in: context) as? CDStrandPick)
        #expect(pick.studentID == studentID.uuidString)
        #expect(pick.subjectRaw == "math")
        #expect(pick.strandID == strandID.uuidString)
        #expect(pick.orderIndex == 1)
        let record = try BackupSchema25Tests.record("ParshaConnection", connectionID, in: context)
        let connection = try #require(record as? CDParshaConnection)
        #expect(connection.key == "chanukah")
        #expect(connection.kind == "chag")
        #expect(connection.note == "Bring it in on the third night")
        #expect(connection.lesson?.objectID == lesson.objectID)
    }

    private static func count(_ entity: String, in context: NSManagedObjectContext) throws -> Int {
        try context.count(for: NSFetchRequest<NSManagedObject>(entityName: entity))
    }

    private static func loadV47() throws -> [String: String] {
        let url = try #require(
            Bundle(for: BundleToken.self).url(forResource: "BackupGolden-v47", withExtension: "json"),
            "Missing BackupGolden-v47.json in the test bundle"
        )
        return try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
    }

    // MARK: - Format 48

    @Test("Strands, picks, parsha connections and a lesson's strand and note flag are written and restore as set")
    func newTypesRoundTrip() async throws {
        let source = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        seedSchema26Records(into: source)
        #expect(CoreDataTestHelpers.save(source), "Fixture save failed")
        let bodies = try BackupGoldenOutputTests.export(source)

        let lesson = try BackupSchema25Tests.row(lessonID, in: bodies["private/Lesson"])
        #expect(lesson["strandID"] as? String == strandID.uuidString)
        #expect(lesson["isTeacherNote"] as? Bool == true)
        let strand = try BackupSchema25Tests.row(strandID, in: bodies["private/Strand"])
        #expect(strand["wholeClassForNow"] as? Bool == true)
        #expect(strand["needsStrandID"] as? String == needsStrandID.uuidString)
        let pick = try BackupSchema25Tests.row(pickID, in: bodies["private/StrandPick"])
        #expect(pick["strandID"] as? String == strandID.uuidString)
        let connection = try BackupSchema25Tests.row(connectionID, in: bodies["private/ParshaConnection"])
        #expect(connection["lessonID"] as? String == lessonID.uuidString, "the connection names its lesson")

        let target = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        try await BackupSchema25Tests.merge(bodies, formatVersion: BackupWriter.formatVersion, into: target)
        #expect(!target.hasChanges)
        try expectSchema26Values(in: target)
    }

    @Test("A merge restore of format 48 overwrites the records here and makes no second copy")
    func mergeIsAnUpsert() async throws {
        let source = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        seedSchema26Records(into: source)
        #expect(CoreDataTestHelpers.save(source), "Fixture save failed")
        let bodies = try BackupGoldenOutputTests.export(source)

        // The same records here, each holding something else.
        let target = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        seedSchema26Records(into: target)
        let lesson = try BackupSchema25Tests.record("Lesson", lessonID, in: target)
        lesson.setValue(nil, forKey: "strandID")
        lesson.setValue(false, forKey: "isTeacherNote")
        let strand = try BackupSchema25Tests.record("Strand", strandID, in: target)
        strand.setValue(Int64(9), forKey: "orderIndex")
        strand.setValue(false, forKey: "wholeClassForNow")
        strand.setValue(nil, forKey: "needsStrandID")
        try BackupSchema25Tests.record("StrandPick", pickID, in: target).setValue("", forKey: "strandID")
        try BackupSchema25Tests.record("ParshaConnection", connectionID, in: target).setValue(nil, forKey: "lesson")
        #expect(CoreDataTestHelpers.save(target), "Target save failed")

        try await BackupSchema25Tests.merge(bodies, formatVersion: BackupWriter.formatVersion, into: target)
        try await BackupSchema25Tests.merge(bodies, formatVersion: BackupWriter.formatVersion, into: target)
        try expectSchema26Values(in: target)
        for entity in ["Lesson", "Strand", "StrandPick", "ParshaConnection"] {
            #expect(try Self.count(entity, in: target) == 1, "\(entity) has a second copy")
        }
    }

    @Test("A merge restore leaves each child one set of picks in a subject: the newer, here or in the backup")
    func mergeKeepsOneSetOfPicks() async throws {
        let older = Date(timeIntervalSince1970: 1_800_000_000)
        let newer = older.addingTimeInterval(86_400)
        let (ava, bea) = (UUID().uuidString, UUID().uuidString)
        let (fractions, decimals) = (UUID().uuidString, UUID().uuidString)
        func pick(_ child: String, _ strand: String, _ stamp: Date, into context: NSManagedObjectContext) {
            BackupSchema25Tests.insert("StrandPick", [
                "id": StrandPickStore.stableID(studentID: child, subject: .math, strandID: strand),
                "studentID": child, "subjectRaw": "math", "strandID": strand, "orderIndex": Int64(0),
                "modifiedAt": stamp
            ], into: context)
        }
        // The backup: Ava on Fractions from before her move, Bea on Decimals
        // after a change this notebook lost.
        let source = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        pick(ava, fractions, older, into: source)
        pick(bea, decimals, newer, into: source)
        #expect(CoreDataTestHelpers.save(source), "Fixture save failed")
        let bodies = try BackupGoldenOutputTests.export(source)

        let target = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        pick(ava, decimals, newer, into: target)
        pick(bea, fractions, older, into: target)
        #expect(CoreDataTestHelpers.save(target), "Target save failed")

        try await BackupSchema25Tests.merge(bodies, formatVersion: BackupWriter.formatVersion, into: target)
        #expect(StrandPickStore.picks(for: ava, in: target)[.math]?.map(\.strandID) == [decimals])
        #expect(StrandPickStore.picks(for: bea, in: target)[.math]?.map(\.strandID) == [decimals])
        #expect(try Self.count("StrandPick", in: target) == 2)
    }

    @Test("A merge restore folds a backup's strand into the one here with its name, and its lessons follow")
    func mergeFoldsStrandTwins() async throws {
        let backupStrand = UUID()
        let source = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        BackupSchema25Tests.insert("Strand", [
            "id": backupStrand, "name": "Operations", "area": "Math", "createdAt": Date(timeIntervalSince1970: 1_000)
        ], into: source)
        #expect(CoreDataTestHelpers.save(source), "Fixture save failed")
        let bodies = try BackupGoldenOutputTests.export(source)

        // Here: the same strand under another id, made later, with a lesson on it.
        let target = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        let hereStrand = UUID()
        BackupSchema25Tests.insert("Strand", [
            "id": hereStrand, "name": "operations", "area": "Math", "createdAt": Date(timeIntervalSince1970: 2_000)
        ], into: target)
        BackupSchema25Tests.insert("Lesson", [
            "id": lessonID, "name": "Long division", "area": "Math", "sequence": "Operations",
            "strandID": hereStrand.uuidString
        ], into: target)
        #expect(CoreDataTestHelpers.save(target), "Target save failed")

        try await BackupSchema25Tests.merge(bodies, formatVersion: BackupWriter.formatVersion, into: target)
        #expect(StrandService.fetchAll(in: target).map(\.id) == [backupStrand])
        let lesson = try BackupSchema25Tests.record("Lesson", lessonID, in: target)
        #expect(lesson.value(forKey: "strandID") as? String == backupStrand.uuidString)
    }

    // MARK: - Format 47

    @Test("A format-47 backup restores with no strands, and leaves a lesson's own strand and note flag")
    func format47BackupKeepsLessonsOwn() async throws {
        let v47 = try Self.loadV47()
        for entity in ["Strand", "StrandPick", "ParshaConnection"] {
            #expect(v47["private/\(entity)"] == nil, "the format-47 reference has \(entity)")
        }
        #expect(v47["private/Lesson"]?.contains(#""isTeacherNote""#) == false)
        #expect(v47["private/Lesson"]?.contains(#""strandID""#) == false)

        let target = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        try await BackupSchema25Tests.merge(v47, formatVersion: 47, into: target)
        let lessonID = try BackupSchema25Tests.firstID(in: v47["private/Lesson"])
        let lesson = try BackupSchema25Tests.record("Lesson", lessonID, in: target)
        #expect(lesson.value(forKey: "strandID") == nil)
        #expect(lesson.value(forKey: "isTeacherNote") as? Bool == false)
        for entity in ["Strand", "StrandPick", "ParshaConnection"] {
            #expect(try Self.count(entity, in: target) == 0, "\(entity) was made by the restore")
        }

        // The launch pass gives the lesson a strand and the guide marks it a
        // note; the same backup merged again leaves both, since it never
        // knew them.
        lesson.setValue(strandID.uuidString, forKey: "strandID")
        lesson.setValue(true, forKey: "isTeacherNote")
        #expect(CoreDataTestHelpers.save(target), "Save failed")
        try await BackupSchema25Tests.merge(v47, formatVersion: 47, into: target)
        #expect(lesson.value(forKey: "strandID") as? String == strandID.uuidString)
        #expect(lesson.value(forKey: "isTeacherNote") as? Bool == true)

        // Not vacuous: the same rows under a format-48 header say the lesson
        // has no strand, and the merge clears it. The note flag isn't
        // optional, so a row without it still leaves the lesson's own.
        try await BackupSchema25Tests.merge(v47, formatVersion: BackupWriter.formatVersion, into: target)
        #expect(lesson.value(forKey: "strandID") == nil)
        #expect(lesson.value(forKey: "isTeacherNote") as? Bool == true)
    }
}
