import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The cold review of schema 26's strands (plan "Library essentials", Step 3
/// review fixes), renames and twins: a rename takes only the lessons still
/// filed under the strand and refuses a name only lessons carry; strand twins
/// are folded after every import, never the reserved "Retired (merged)"
/// strand, and a switch turned off stays off through a twin. In-memory
/// stores only. Picks and their fallback: `StrandPickReviewFixTests`.
@Suite("Strand review fixes: renames and twins")
@MainActor
struct StrandReviewFixTests {

    private func makeContext() throws -> NSManagedObjectContext {
        try CoreDataTestHelpers.makeInMemoryStack().viewContext
    }

    /// A lesson filed under `area` › `sequence` and linked to its strand, as
    /// every write path files one.
    @discardableResult
    private func filed(
        _ name: String, _ area: String, _ sequence: String, in context: NSManagedObjectContext
    ) -> CDLesson {
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: name, area: area, sequence: sequence)
        StrandService.assign(lesson)
        return lesson
    }

    private func strand(_ area: String, _ name: String, in context: NSManagedObjectContext) throws -> CDStrand {
        try #require(StrandService.Index(context: context).strand(area: area, name: name))
    }

    // MARK: - 1. A rename takes only the lessons still filed under the strand

    @Test("A rename leaves a lesson an older build moved away where it was moved, and only relinks it")
    func renameLeavesMovedLessons() throws {
        let context = try makeContext()
        let staying = filed("Halves", "Math", "Fractions", in: context)
        let movedWithin = filed("Tenths", "Math", "Fractions", in: context)
        let movedOut = filed("Rays", "Math", "Fractions", in: context)
        filed("Place value", "Math", "Decimals", in: context)
        let fractions = try strand("Math", "Fractions", in: context)
        let fractionsID = try #require(fractions.id?.uuidString)
        // An older build moves two lessons by their text alone: the link stays.
        movedWithin.sequence = "Decimals"
        movedOut.area = "Geometry"
        movedOut.sequence = "Lines"
        #expect(CoreDataTestHelpers.save(context))
        #expect(movedWithin.strandID == fractionsID && movedOut.strandID == fractionsID)

        #expect(try StrandService.rename(fractions, to: "Fractions I") == 1)

        #expect(staying.sequence == "Fractions I")
        #expect(movedWithin.sequence == "Decimals", "the move isn't undone")
        #expect(movedOut.area == "Geometry" && movedOut.sequence == "Lines", "no phantom sub-area in Geometry")
        let decimals = try strand("Math", "Decimals", in: context)
        #expect(movedWithin.strandID == decimals.id?.uuidString, "its link follows where it is filed")
        let lines = try strand("Geometry", "Lines", in: context)
        #expect(movedOut.strandID == lines.id?.uuidString)
    }

    @Test("A rename takes a lesson filed under an area spelled with spaces")
    func renameFindsAreaSpelledWithSpaces() throws {
        let context = try makeContext()
        let linked = filed("Halves", "Math", "Fractions", in: context)
        // An older build's lesson: the area has a stray space and no strand link.
        let unlinked = CoreDataTestHelpers.seedLesson(
            in: context, name: "Thirds", area: "Math ", sequence: "Fractions"
        )
        #expect(CoreDataTestHelpers.save(context))

        #expect(try StrandService.rename(try strand("Math", "Fractions", in: context), to: "Parts") == 2)
        #expect(linked.sequence == "Parts")
        #expect(unlinked.sequence == "Parts")
    }

    @Test("A merged-away lesson still linked to the strand stays retired and hidden after a rename")
    func renameLeavesRetiredLessons() throws {
        let context = try makeContext()
        filed("Halves", "Math", "Fractions", in: context)
        let retired = filed("Halves (twin)", "Math", "Fractions", in: context)
        let fractions = try strand("Math", "Fractions", in: context)
        // Retired by its text; its link not moved yet.
        retired.sequence = LessonRetirement.strandName
        #expect(CoreDataTestHelpers.save(context))
        #expect(retired.strandID == fractions.id?.uuidString)

        try StrandService.rename(fractions, to: "Fractions I")

        #expect(retired.isRetired, "still filed under Retired (merged)")
        #expect(retired.sequence == LessonRetirement.strandName)
        #expect(!retired.isGivable)
        let reserved = try strand("Math", LessonRetirement.strandName, in: context)
        #expect(retired.strandID == reserved.id?.uuidString)
    }

    // MARK: - 2. A rename refuses a name only lessons carry

    @Test("A rename to a sub-area that exists only as lessons' text is refused; changing only the capitals isn't")
    func renameRefusesTextOnlySubArea() throws {
        let context = try makeContext()
        let halves = filed("Halves", "Math", "Fractions", in: context)
        // A sub-area an older build made: lessons, no strand record yet.
        let pointNine = CoreDataTestHelpers.seedLesson(
            in: context, name: "Point nine", area: " math", sequence: "Decimals "
        )
        #expect(CoreDataTestHelpers.save(context))
        let fractions = try strand("Math", "Fractions", in: context)
        #expect(StrandService.Index(context: context).strand(area: "Math", name: "Decimals") == nil)

        #expect(throws: StrandService.RenameError.nameTaken("Decimals")) {
            try StrandService.rename(fractions, to: "decimals")
        }
        #expect(fractions.name == "Fractions" && halves.sequence == "Fractions", "nothing renamed")
        #expect(pointNine.sequence == "Decimals ")
        #expect(try StrandService.rename(fractions, to: "FRACTIONS") == 1, "only the capitals: the same strand")
    }
}
