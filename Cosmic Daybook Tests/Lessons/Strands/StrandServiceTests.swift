import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Strands as records (schema 26, plan "Library essentials", Step 3): every
/// write that files a lesson keeps its `strandID` in step through
/// `StrandService.assign`; a rename keeps the strand's id, so its place and
/// each child's pick of it carry over; two records of one strand fold into
/// one. In-memory stores only.
@Suite("Strand service")
@MainActor
struct StrandServiceTests {

    private func makeContext() throws -> NSManagedObjectContext {
        try CoreDataTestHelpers.makeInMemoryStack().viewContext
    }

    @discardableResult
    private func lesson(
        _ name: String, area: String, sequence: String, in context: NSManagedObjectContext
    ) -> CDLesson {
        let lesson = CDLesson(context: context)
        lesson.name = name
        lesson.area = area
        lesson.sequence = sequence
        return lesson
    }

    private func strands(in context: NSManagedObjectContext) -> [CDStrand] {
        StrandService.fetchAll(in: context)
    }

    // MARK: - Filing

    @Test("A filed lesson gets the strand its area and sub-area name, the same however they are spelled")
    func assignFindsOrMakesTheStrand() throws {
        let context = try makeContext()
        let first = lesson("Long division", area: "Math", sequence: "Operations", in: context)
        let second = lesson("Checkerboard", area: " math ", sequence: "OPERATIONS ", in: context)
        let strand = try #require(StrandService.assign(first))
        StrandService.assign(second)

        #expect(strand.id == StrandService.stableID(area: "Math", name: "Operations"))
        #expect(strand.name == "Operations" && strand.area == "Math")
        #expect(first.strandID == strand.id?.uuidString)
        #expect(second.strandID == strand.id?.uuidString, "one strand for both spellings")
        #expect(strands(in: context).count == 1)
        #expect(StrandService.stableID(area: "MATH", name: " operations") == strand.id, "the id is the same anywhere")
    }

    @Test("An unfiled lesson has no strand, and moving one to Ungrouped clears it")
    func unfiledLessonsHaveNoStrand() throws {
        let context = try makeContext()
        let loose = lesson("Free choice", area: "Math", sequence: "", in: context)
        #expect(StrandService.assign(loose) == nil)
        #expect(loose.strandID == nil)
        #expect(strands(in: context).isEmpty)

        let filed = lesson("Bead frame", area: "Math", sequence: "Operations", in: context)
        StrandService.assign(filed)
        #expect(filed.strandID != nil)
        filed.sequence = ""
        StrandService.assign(filed)
        #expect(filed.strandID == nil)
    }

    @Test("A new strand goes after the area's others")
    func newStrandsGoLast() throws {
        let context = try makeContext()
        let first = try #require(StrandService.assign(lesson("A", area: "Math", sequence: "Numeration", in: context)))
        let second = try #require(StrandService.assign(lesson("B", area: "Math", sequence: "Fractions", in: context)))
        let nouns = lesson("C", area: "Language", sequence: "Nouns", in: context)
        let elsewhere = try #require(StrandService.assign(nouns))
        #expect(second.orderIndex == first.orderIndex + 1)
        #expect(elsewhere.orderIndex == 0, "each area counts its own")
        #expect(StrandService.orderedNames(inArea: "math", in: context) == ["Numeration", "Fractions"])
        #expect(StrandService.orderedNames(inArea: "Geometry", in: context) == nil)
    }

    @Test("Add Lesson, a drag to another sub-area, and the lesson editor file the lesson's strand")
    func writePathsAssign() throws {
        let context = try makeContext()
        let repository = LessonRepository(context: context)
        let made = try repository.createLesson(name: "Stamp game", area: "Math", sequence: "Operations")
        let operations = try #require(StrandService.strand(id: made.strandID, in: context))
        #expect(operations.name == "Operations")

        try LessonSequenceOrdering.moveToEnd(made, ofSequence: "Fractions", after: [])
        let fractions = try #require(StrandService.strand(id: made.strandID, in: context))
        #expect(fractions.name == "Fractions" && fractions.id != operations.id)

        #expect(CoreDataTestHelpers.save(context))
        var draft = LessonEditDraft(lesson: made)
        let onDisk = LessonEditDraft(lesson: made)
        draft.sequence = "Squaring"
        #expect(try draft.apply(to: made))
        let squaring = try #require(StrandService.strand(id: made.strandID, in: context))
        #expect(squaring.name == "Squaring")

        // A failed save puts the lesson back, and the strand it made goes.
        onDisk.restore(made)
        #expect(made.strandID == fractions.id?.uuidString)
        #expect(squaring.isDeleted || squaring.managedObjectContext == nil)
        #expect(!strands(in: context).contains { $0.name == "Squaring" })
    }

    // MARK: - Renaming

    @Test("A rename keeps the strand's id and place, refiles its lessons, and a child's pick still names it")
    func renameKeepsIdentity() throws {
        let context = try makeContext()
        let first = try #require(StrandService.assign(lesson("A", area: "Math", sequence: "Numeration", in: context)))
        let strand = try #require(StrandService.assign(lesson("B", area: "Math", sequence: "Operations", in: context)))
        let sibling = lesson("C", area: "Math", sequence: "Operations", in: context)
        StrandService.assign(sibling)
        StrandService.assign(lesson("D", area: "Math", sequence: "Fractions", in: context))
        let pick = CDStrandPick(context: context)
        pick.studentID = UUID().uuidString
        pick.subjectRaw = UpNextSubject.math.rawValue
        pick.strandID = strand.id?.uuidString ?? ""
        let settings = CDLessonSequenceSettings(context: context)
        settings.area = "Math"
        settings.sequence = "operations"
        #expect(CoreDataTestHelpers.save(context))
        let idBefore = strand.id
        let placeBefore = strand.orderIndex

        let rewritten = try StrandService.rename(strand, to: "Long Operations")
        #expect(rewritten == 2)
        #expect(strand.id == idBefore)
        #expect(strand.orderIndex == placeBefore)
        #expect(sibling.sequence == "Long Operations" && sibling.strandID == idBefore?.uuidString)
        #expect(pick.strandID == idBefore?.uuidString, "the child's current strand is the same record")
        #expect(settings.sequence == "Long Operations", "the sub-area's rules follow")
        let order = StrandService.orderedNames(inArea: "Math", in: context)
        #expect(order == ["Numeration", "Long Operations", "Fractions"])
        #expect(first.name == "Numeration")

        // A lesson filed later under the new name joins the same strand; one
        // under the old name makes a new one, never the renamed one's id.
        let later = lesson("E", area: "Math", sequence: "long operations", in: context)
        #expect(StrandService.assign(later) === strand)
        let old = try #require(StrandService.assign(lesson("F", area: "Math", sequence: "Operations", in: context)))
        #expect(old !== strand && old.id != idBefore)
    }

    @Test("A rename to a name the area already has, or to nothing, is refused")
    func renameRefusals() throws {
        let context = try makeContext()
        let strand = try #require(StrandService.assign(lesson("A", area: "Math", sequence: "Operations", in: context)))
        StrandService.assign(lesson("B", area: "Math", sequence: "Fractions", in: context))
        #expect(throws: StrandService.RenameError.nameTaken("Fractions")) {
            try StrandService.rename(strand, to: " fractions ")
        }
        #expect(throws: StrandService.RenameError.emptyName) { try StrandService.rename(strand, to: "  ") }
        #expect(strand.name == "Operations")
        // Only the capitals: allowed, the same strand.
        #expect(try StrandService.rename(strand, to: "OPERATIONS") == 1)
        #expect(strand.name == "OPERATIONS")
    }

    // MARK: - Twins

    @Test("Two records of one strand fold into the older: lessons, picks and switches move to it")
    func mergeTwinsFolds() throws {
        let context = try makeContext()
        let keeper = CDStrand(context: context)
        keeper.area = "Math"
        keeper.name = "Operations"
        keeper.createdAt = Date(timeIntervalSince1970: 1_000)
        let twin = CDStrand(context: context)
        twin.area = " math"
        twin.name = "operations"
        twin.createdAt = Date(timeIntervalSince1970: 2_000)
        twin.wholeClassForNow = true
        twin.upNextModeRaw = UpNextMode.inOrder.rawValue
        let keeperID = try #require(keeper.id?.uuidString)
        let twinID = try #require(twin.id?.uuidString)

        let onTwin = lesson("A", area: "Math", sequence: "Operations", in: context)
        onTwin.strandID = twinID
        let child = UUID().uuidString
        let bothPicks = [keeperID, twinID].map { id in
            let pick = CDStrandPick(context: context)
            pick.studentID = child
            pick.subjectRaw = "math"
            pick.strandID = id
            return pick
        }
        let otherChildPick = CDStrandPick(context: context)
        otherChildPick.studentID = UUID().uuidString
        otherChildPick.subjectRaw = "math"
        otherChildPick.strandID = twinID
        let needing = CDStrand(context: context)
        needing.area = "Math"
        needing.name = "Fractions"
        needing.needsStrandID = twinID
        // As two devices' records arrive: saved, so a delete reads as one.
        #expect(CoreDataTestHelpers.save(context))

        #expect(StrandService.mergeTwins(in: context) == 1)
        #expect(twin.isDeleted)
        #expect(onTwin.strandID == keeperID)
        #expect(keeper.wholeClassForNow, "whole class for now on either stays on")
        #expect(keeper.upNextModeRaw == UpNextMode.inOrder.rawValue)
        #expect(bothPicks[1].isDeleted, "the child keeps one pick of the strand")
        #expect(!bothPicks[0].isDeleted)
        #expect(otherChildPick.strandID == keeperID)
        #expect(needing.needsStrandID == keeperID)
        #expect(StrandService.mergeTwins(in: context) == 0, "a second run finds nothing")
    }

    // MARK: - Parsha connections

    @Test("Deleting a lesson deletes its parsha connections")
    func deletionTakesConnections() throws {
        let context = try makeContext()
        let target = lesson("The flood", area: "History", sequence: "", in: context)
        target.id = UUID()
        let connection = CDParshaConnection(context: context)
        connection.key = "noach"
        connection.lesson = target
        #expect(CoreDataTestHelpers.save(context))

        let lessonID = try #require(target.id)
        LessonDeletion.apply(LessonDeletion.plan(for: lessonID, in: context), in: context)
        #expect(CoreDataTestHelpers.save(context))
        #expect(try context.count(for: CDFetchRequest(CDParshaConnection.self)) == 0)
    }
}
