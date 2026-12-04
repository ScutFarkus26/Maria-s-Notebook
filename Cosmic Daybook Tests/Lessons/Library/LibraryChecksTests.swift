import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The library check (`LibraryChecks`, plan "Library essentials", Step 2):
/// each check over plain lesson copies, with real-looking names, then the
/// store-reading ones.
@Suite("Library checks")
@MainActor
struct LibraryChecksTests {

    private func item(
        _ name: String, _ area: String = "Math", _ sequence: String = "Counting", order: Int = 0,
        album: String? = nil, page: Int = 0
    ) -> LibraryChecks.Item {
        LibraryChecks.Item(
            id: UUID(), name: name, area: area, sequence: sequence, order: order, albumID: album, albumPage: page
        )
    }

    // MARK: - Same name in two strands

    @Test("The same name in two strands is listed once with both places; case, spacing and punctuation don't hide it")
    func sameNameInTwoStrands() {
        let report = LibraryChecks.run(lessons: [
            item("Area of a Circle", "Geometry", "Circle"),
            item("area of a  circle.", "Math", "Area"),
            item("Pink Tower", "Sensorial", "Visual"),
            item("Pink Tower", "Sensorial", "Visual", order: 1)
        ])
        let section = report.section(.sameNameInTwoStrands)
        #expect(section?.count == 1)
        let finding = section?.findings.first
        #expect(finding?.summary == "\"Area of a Circle\" is in 2 strands")
        #expect(finding?.lines.map(\.text) == ["Area of a Circle, Geometry › Circle", "area of a  circle., Math › Area"])
    }

    // MARK: - Near duplicates

    @Test("Real-looking pairs: spacing and a letter or two apart are caught")
    func similarPairsCaught() {
        #expect(LibraryChecks.areSimilar("Checker Board", "Checkerboard"))
        #expect(LibraryChecks.areSimilar("Decimal Fraction Checkerboard", "Decimal Fraction Chekerboard"))
        #expect(LibraryChecks.areSimilar("Long Chain Multiplication", "Long Chain Multiplicaton"))
        #expect(LibraryChecks.areSimilar("Stamp Game Dynamic Addition", "Stamp Game Dinamic Additon"))
    }

    @Test("Real-looking pairs that are different lessons are left alone")
    func similarPairsIgnored() {
        #expect(!LibraryChecks.areSimilar("Addition Snake Game", "Addition Strip Board"))
        #expect(!LibraryChecks.areSimilar("Bead Stair Part 1", "Bead Stair Part 2"))
        #expect(!LibraryChecks.areSimilar("Constructive Triangles A", "Constructive Triangles B"))
        #expect(!LibraryChecks.areSimilar("Lesson 11", "Lesson 12"))
        #expect(!LibraryChecks.areSimilar("Cube Root", "Cube Roots"))
        #expect(!LibraryChecks.areSimilar("Golden Beads", "Golden Beads"))
    }

    @Test("Near duplicates are found within an area only, in one finding per cluster")
    func similarWithinArea() {
        let report = LibraryChecks.run(lessons: [
            item("Checker Board", "Math", "Multiplication"),
            item("Checkerboard", "Math", "Multiplication", order: 1),
            item("Checkerboard", "Geometry", "Other"),
            item("Bead Frame", "Math", "Multiplication", order: 2)
        ])
        let section = report.section(.similarNames)
        #expect(section?.count == 1)
        #expect(section?.findings.first?.lines.count == 2)
    }

    // MARK: - Placeholder names

    @Test("Placeholder names: the list and the numbered style, not real names")
    func placeholders() {
        for name in ["", "  ", "Unnamed in the album", "Untitled", "untitled 3", "New Lesson", "Lesson 1", "lesson"] {
            #expect(LibraryChecks.isPlaceholder(name), "\(name)")
        }
        for name in ["Lesson on Fractions", "Unnamed Variable", "Golden Beads", "Newton's Lesson"] {
            #expect(!LibraryChecks.isPlaceholder(name), "\(name)")
        }
        let report = LibraryChecks.run(lessons: [item("Unnamed in the album", "Math", "Fractions"), item("Fractions")])
        #expect(report.section(.placeholderNames)?.count == 1)
    }

    // MARK: - Strand names

    @Test("Strand names one letter apart or differing only by case or spacing are listed with their counts")
    func similarStrands() {
        let report = LibraryChecks.run(lessons: [
            item("A", "Geometry", "Measurement"), item("B", "Geometry", "Measurement", order: 1),
            item("C", "Geometry", "Measurment"),
            item("D", "Math", "Bead Frame"), item("E", "Math", "Beadframe"),
            item("F", "Math", "Level 1"), item("G", "Math", "Level 2")
        ])
        let section = report.section(.similarStrandNames)
        #expect(section?.count == 2)
        let geometry = section?.findings.first { $0.summary.hasSuffix("Geometry") }
        #expect(geometry?.lines.map(\.text) == ["Measurement (2 lessons)", "Measurment (1 lesson)"])
    }

    // MARK: - Album order

    @Test("Album order lists the lessons out of place, not the ones in step")
    func albumOrderOutOfPlace() {
        let lessons = [
            item("First", order: 0, album: "Math 1.pdf", page: 3),
            item("Second", order: 1, album: "Math 1.pdf", page: 4),
            item("Fourth", order: 2, album: "Math 1.pdf", page: 8),
            item("Third", order: 3, album: "Math 1.pdf", page: 6),
            item("Unlinked", order: 4)
        ]
        let section = LibraryChecks.run(lessons: lessons).section(.albumOrder)
        #expect(section?.count == 1)
        let finding = section?.findings.first
        #expect(finding?.summary == "Math › Counting, against Math 1: 1 of 4 out of place")
        #expect(finding?.lines.count == 1)
        #expect(finding?.lines.first?.text == "Third: number 4 in the strand, page 7 in the album")
    }

    @Test("In album order, a shared page, another album and a lone lesson raise nothing")
    func albumOrderQuiet() {
        let lessons = [
            item("A", order: 0, album: "One.pdf", page: 2), item("B", order: 1, album: "One.pdf", page: 2),
            item("C", order: 2, album: "One.pdf", page: 5),
            item("D", "Math", "Other", order: 0, album: "Two.pdf", page: 9)
        ]
        #expect(LibraryChecks.run(lessons: lessons).section(.albumOrder)?.findings.isEmpty == true)
    }

    @Test("The longest run in page order stays")
    func longestRun() {
        #expect(LibraryChecks.longestInOrder([1, 2, 3, 4]) == [0, 1, 2, 3])
        #expect(LibraryChecks.longestInOrder([5, 1, 2, 3]) == [1, 2, 3])
        #expect(LibraryChecks.longestInOrder([]).isEmpty)
    }

    // MARK: - Whole report and text

    @Test("An empty library has nothing to look at, and the text says so for every check")
    func emptyReport() {
        let report = LibraryChecks.run(lessons: [])
        #expect(report.total == 0)
        #expect(report.sections.count == LibraryChecks.Kind.allCases.count)
        for section in report.sections {
            #expect(LibraryChecks.lines(for: section).first?.contains(": none.") == true)
        }
    }

    @Test("The text cites each lesson by id")
    func textCitesLessons() throws {
        let first = item("Pink Tower", "Sensorial", "Visual")
        let second = item("Pink Tower", "Sensorial", "Other")
        let section = try #require(
            LibraryChecks.run(lessons: [first, second]).section(.sameNameInTwoStrands)
        )
        let text = LibraryChecks.lines(for: section).joined(separator: "\n")
        #expect(text.contains("Same name in two strands: 1."))
        #expect(text.contains("[lesson id=\(try #require(first.id).uuidString)] Pink Tower, Sensorial › Visual"))
    }

    // MARK: - From the store

    @Test("Coming up: planned in 7 school days with no pages; given plans, far days and lessons with pages are not")
    func upcomingNoPages() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let today = try CoreDataTestHelpers.day("2026-12-07") // a Monday
        let planned = CoreDataTestHelpers.seedLesson(
            in: context, name: "Planned bare", area: "Math", sequence: "Add"
        )
        let withPages = CoreDataTestHelpers.seedLesson(
            in: context, name: "Planned pages", area: "Math", sequence: "Add"
        )
        let far = CoreDataTestHelpers.seedLesson(in: context, name: "Far off", area: "Math", sequence: "Add")
        let given = CoreDataTestHelpers.seedLesson(in: context, name: "Given", area: "Math", sequence: "Add")
        for lesson in [planned, withPages, far, given] { lesson.id = UUID() }
        let pages = CDLessonAttachment(context: context)
        pages.fileName = "Planned pages — remade album pages.pdf"
        pages.fileType = "pdf"
        pages.attachedAt = today
        pages.scope = .lesson
        pages.lesson = withPages

        func plan(_ lesson: CDLesson, on day: String, state: LessonAssignmentState = .scheduled) throws {
            let assignment = CDLessonAssignment(context: context)
            assignment.id = UUID()
            assignment.lessonID = try #require(lesson.id).uuidString
            assignment.scheduledFor = try CoreDataTestHelpers.day(day)
            assignment.stateRaw = state.rawValue
        }
        try plan(planned, on: "2026-12-09")
        try plan(withPages, on: "2026-12-08")
        try plan(far, on: "2026-12-31")
        try plan(given, on: "2026-12-08", state: .presented)
        #expect(CoreDataTestHelpers.save(context))

        let report = LibraryChecks.report(in: context, today: today)
        let section = try #require(report.section(.upcomingNoPages))
        #expect(section.findings.map(\.summary) == ["Planned bare, in Math › Add"])
    }

    @Test("Notes for you that children's records point at are listed with what points at them, and nothing else")
    func notesWithRecords() throws {
        let kind = try #require(LibraryChecks.Kind(rawValue: "notesWithRecords"))
        let context = try CoreDataTestHelpers.makeContext()
        let initial = CoreDataTestHelpers.seedLesson(
            in: context, name: "Initial Notes", area: "Math", sequence: "Fractions"
        )
        initial.isTeacherNote = true
        let final = CoreDataTestHelpers.seedLesson(
            in: context, name: "Final Notes", area: "Math", sequence: "Fractions"
        )
        final.isTeacherNote = true
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Halves", area: "Math", sequence: "Fractions")
        let ava = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava", lastName: "Stone", level: .upper)
        let bea = CoreDataTestHelpers.seedStudent(in: context, firstName: "Bea", lastName: "Kahn", level: .upper)
        let noteID = try #require(initial.id?.uuidString)
        let (avaID, beaID) = (try #require(ava.id), try #require(bea.id))
        // A presentation record filed under the id in lower case, as a hand edit can.
        let record = CDLessonPresentation(context: context)
        record.id = UUID()
        record.lessonID = noteID.lowercased()
        record.studentID = avaID.uuidString
        _ = PresentationFactory.makePresented(
            lessonID: try #require(initial.id), studentIDs: [avaID, beaID], context: context
        )
        CoreDataTestHelpers.seedWorkModel(in: context, studentID: beaID, lessonID: try #require(initial.id))
        CoreDataTestHelpers.seedWorkModel(in: context, studentID: avaID, lessonID: try #require(lesson.id))
        #expect(CoreDataTestHelpers.save(context))

        let section = try #require(LibraryChecks.report(in: context).section(kind))
        #expect(section.title == "Notes for you that already have children's records")
        let finding = try #require(section.findings.first)
        #expect(section.count == 1, "Final Notes has nothing, and Halves is a lesson")
        #expect(finding.lines.map(\.lessonID) == [initial.id])
        #expect(finding.summary.hasPrefix("\"Initial Notes\", Math › Fractions: "))
        #expect(finding.summary.contains("Ava S") && finding.summary.contains("Bea K"))
        #expect(finding.summary.contains("1 work"))
        #expect(!context.hasChanges, "read-only")
    }

    @Test("The report over a store leaves every lesson as it was")
    func readOnly() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Untitled", area: "Math", sequence: "Add")
        lesson.orderInSequence = 4
        #expect(CoreDataTestHelpers.save(context))
        let report = LibraryChecks.report(in: context)
        #expect(report.section(.placeholderNames)?.count == 1)
        #expect(!context.hasChanges)
        #expect(lesson.name == "Untitled")
        #expect(lesson.orderInSequence == 4)
    }
}
