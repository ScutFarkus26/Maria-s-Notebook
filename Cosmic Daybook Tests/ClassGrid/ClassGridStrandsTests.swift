import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The Class Grid's By Strand view (plan "Library essentials", Step 7): a row
/// per child, a column per strand in taught order, each cell lessons had of
/// the strand's lessons by the grid's ladder, the current Up next strand
/// marked; a pick goes through Up next's ledger; Claude's `class_progress`
/// view `by_strand` prints the same grid.
@Suite("Class Grid by strand", .serialized)
@MainActor
struct ClassGridStrandsTests {

    // MARK: - Pure

    private let ava = CurriculumStudentRef(
        id: UUID(), firstName: "Ava", lastName: "Stone", nickname: nil, levelRaw: "upper",
        dateStarted: nil, isEnrolled: true
    )
    private let ben = CurriculumStudentRef(
        id: UUID(), firstName: "Ben", lastName: "Reed", nickname: nil, levelRaw: "upper",
        dateStarted: nil, isEnrolled: true
    )

    private func lesson(_ name: String, _ strand: String, _ order: Int) -> CurriculumLessonRef {
        CurriculumLessonRef(
            id: UUID(), name: name, area: "Geometry", sequence: strand, section: "",
            orderInSequence: order, sortIndex: order, greatLessonRaw: nil, isStory: false, isKeyLesson: false
        )
    }

    private func given(
        _ lesson: CurriculumLessonRef, to children: [CurriculumStudentRef]
    ) -> CurriculumPresentationRef {
        CurriculumPresentationRef(
            id: UUID(), lessonID: lesson.id, studentIDs: children.map(\.id),
            presentedAt: Date(timeIntervalSince1970: 1_779_000_000), confirmedStudentIDs: []
        )
    }

    @Test("Columns follow the taught order; cells count lessons had (a mastery mark too); the current strand is marked")
    func positions() {
        let lines = [lesson("Line 1", "Lines", 1), lesson("Line 2", "Lines", 2), lesson("Line 3", "Lines", 3)]
        let angles = [lesson("Angle 1", "Angles", 1), lesson("Angle 2", "Angles", 2)]
        let loose = lesson("Loose", "", 1)
        let late = lesson("New 1", "Polygons", 1)
        var input = CurriculumMapInput(lessons: lines + angles + [loose, late], students: [ava, ben])
        input.presentations = [given(lines[0], to: [ava, ben]), given(lines[1], to: [ava]), given(angles[0], to: [ava])]
        // A mastery mark with no presentation still counts as had.
        input.masteries = [CurriculumMasteryRef(
            id: UUID(), studentID: ava.id, lessonID: angles[1].id, isMastered: true,
            presentedAt: nil, masteredAt: Date(timeIntervalSince1970: 1_779_100_000), lastObservedAt: nil
        )]

        let grid = ClassGridEngine.strandGrid(
            area: "Geometry", order: ["Lines", "", "Angles"], input: input, students: [ava, ben],
            current: [ava.id: ["Lines"], ben.id: []]
        )
        #expect(grid.columns.map(\.title) == ["Lines", "Other", "Angles", "Polygons"],
                "the order given, then a strand it doesn't name, last")
        let avaRow = grid.rows[0]
        #expect(avaRow.cells.map(\.fraction) == ["2/3", "0/1", "2/2", "0/1"])
        #expect(avaRow.cells.map(\.label) == ["2 of 3", "–", "Done", "–"])
        #expect(avaRow.cells.map(\.isCurrent) == [true, false, false, false])
        #expect(avaRow.cells[0].next?.name == "Line 3")
        #expect(avaRow.upNext == .strand(name: "Lines", next: "Line 3"))
        let benRow = grid.rows[1]
        #expect(benRow.cells.map(\.fraction) == ["1/3", "0/1", "0/2", "0/1"])
        #expect(benRow.cells[0].progress == .started)
        #expect(benRow.upNext == .pick, "on the line with no strand in the subject")
    }

    @Test("A child off Up next's line has no Up next; one whose strand is in another album says so")
    func upNextStates() {
        let lines = [lesson("Line 1", "Lines", 1)]
        let input = CurriculumMapInput(lessons: lines, students: [ava, ben])
        let grid = ClassGridEngine.strandGrid(
            area: "Geometry", order: ["Lines"], input: input, students: [ava, ben],
            current: [ben.id: []], elsewhere: [ben.id]
        )
        #expect(grid.rows[0].upNext == nil)
        #expect(grid.rows[1].upNext == .elsewhere)
        #expect(grid.rows[0].cells[0].label == "–")
    }

    @Test("The grid as text: strands numbered with their counts, cells 3/8, the current strand starred")
    func asText() {
        let lines = [lesson("Line 1", "Lines", 1), lesson("Line 2", "Lines", 2)]
        let angles = [lesson("Angle 1", "Angles", 1)]
        var input = CurriculumMapInput(lessons: lines + angles, students: [ava, ben])
        input.presentations = [given(lines[0], to: [ava])]
        let grid = ClassGridEngine.strandGrid(
            area: "Geometry", order: ["Lines", "Angles"], input: input, students: [ava, ben],
            current: [ava.id: ["Lines"], ben.id: []]
        )
        let text = ClassGridEngine.strandGridText(grid) { $0.firstName }
        let rows = text.components(separatedBy: "\n")
        #expect(rows.contains("Strands: 1 Lines (2) · 2 Angles (1)"))
        #expect(rows.contains("Ava: 1 1/2* · 2 0/1 — Up next: Lines, next Line 2"))
        #expect(rows.contains("Ben: 1 0/2 · 2 0/1 — Up next: no strand picked"))
        let empty = ClassGridEngine.StrandGrid(area: "Art", columns: [], rows: [])
        #expect(ClassGridEngine.strandGridText(empty) { $0.firstName } == "Art has no strands with lessons to give.")
    }

    // MARK: - From the notebook

    private struct Notebook {
        let context: NSManagedObjectContext
        let ava: CDStudent
        let lines: [CDLesson]
    }

    /// Geometry: Lines (three lessons, a note for you and a merged-away lesson
    /// filed with them) and Angles (two); Ava (upper elementary) had the
    /// first two lines.
    private func makeNotebook() throws -> Notebook {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        func seed(_ name: String, _ strand: String, _ order: Int64) -> CDLesson {
            let lesson = CoreDataTestHelpers.seedLesson(in: context, name: name, area: "Geometry", sequence: strand)
            lesson.orderInSequence = order
            StrandService.assign(lesson)
            return lesson
        }
        let lines = (1...3).map { seed("Line \($0)", "Lines", Int64($0)) }
        _ = (1...2).map { seed("Angle \($0)", "Angles", Int64($0)) }
        let note = seed("About the lines", "Lines", 0)
        note.isTeacherNote = true
        _ = seed("Line one again", LessonRetirement.strandName, 1)
        let ava = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava", lastName: "Upper", level: .upper)
        let avaID = try #require(ava.id)
        for line in lines.prefix(2) {
            _ = PresentationFactory.makePresented(
                lessonID: try #require(line.id), studentIDs: [avaID], context: context
            )
        }
        #expect(CoreDataTestHelpers.save(context))
        return Notebook(context: context, ava: ava, lines: lines)
    }

    @Test("From the notebook, notes for you and merged lessons are never columns or counted")
    func notesAndRetiredLeftOut() throws {
        let notebook = try makeNotebook()
        let input = CurriculumMapLoader.snapshot(in: notebook.context)
        let order = ClassGridStrandOrder.strandNames(
            in: "Geometry", lessons: input.lessons.filter { $0.area == "Geometry" },
            strands: input.strandPlaces(inArea: "Geometry")
        )
        let student = try #require(input.students.first)
        let grid = ClassGridEngine.strandGrid(
            area: "Geometry", order: order, input: input, students: [student], current: [:]
        )
        #expect(Set(grid.columns.map(\.title)) == ["Lines", "Angles"])
        let lines = try #require(grid.columns.firstIndex { $0.name == "Lines" })
        #expect(grid.columns[lines].lessons.count == 3, "the note for you isn't one of the strand's lessons")
        #expect(grid.rows.first?.cells[lines].fraction == "2/3")
    }

    @Test("Picking a strand writes Up next's pick, and the grid and class_progress by_strand show it")
    func pickAndText() async throws {
        let notebook = try makeNotebook()
        let avaID = try #require(notebook.ava.id)
        defer { SyncedPreferencesStore.shared.remove(key: UpNextLedger.strandsKeyPrefix + avaID.uuidString) }

        let message = ClassGridStrandPicks.pick(
            strand: "Angles", area: "Geometry", for: avaID, name: "Ava", in: notebook.context
        )
        #expect(message == "Ava now follows Angles in Geometry.")
        #expect(!notebook.context.hasChanges, "saved")
        let picks = StrandPickStore.picks(for: avaID.uuidString, in: notebook.context)
        let index = StrandService.Index(context: notebook.context)
        let angles = try #require(index.strand(area: "Geometry", name: "Angles"))
        #expect(picks[.geometry]?.map(\.strandID) == [try #require(angles.id?.uuidString)])
        #expect(ClassGridStrandPicks.current(area: "Geometry", in: notebook.context).strands[avaID] == ["Angles"])

        let tools = MCPNotebookTools.makeTools(context: { notebook.context })
        let tool = try #require(tools.first { $0.name == "class_progress" })
        let output = try await tool.handler(["view": .string("by_strand"), "area": .string("geometry")])
        let rows = output.components(separatedBy: "\n")
        #expect(rows.contains("Strands: 1 Lines (3) · 2 Angles (2)"), "\(output)")
        #expect(rows.contains("Ava U: 1 2/3 · 2 0/2* — Up next: Angles, next Angle 1"), "\(output)")
    }

    @Test("A strand pick in the Sample Class asks the Sample Class for a top-up, never My Class")
    func samplePickTopUpStaysApart() throws {
        let notebook = try makeNotebook()
        let avaID = try #require(notebook.ava.id)
        let suite = UpNextLedger.sampleClassSuiteName
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        notebook.context.persistentStoreCoordinator?.name = CoreDataStack.sampleClassroomCoordinatorName
        let today = AppCalendar.startOfDay(Date())
        let myClass = UpNextLedger.inMemory()
        myClass.setWritten([], on: today)
        UpNextLedger.sampleClass.setWritten([], on: today)

        let message = ClassGridStrandPicks.pick(
            strand: "Angles", area: "Geometry", for: avaID, name: "Ava", in: notebook.context, ledger: myClass
        )
        #expect(message == "Ava now follows Angles in Geometry.")
        #expect(!myClass.topUpRequested(on: today), "My Class is never asked from the Sample Class")
        #expect(UpNextLedger.sampleClass.topUpRequested(on: today))
    }

    @Test("History fills Geography or Biology; an area Up next doesn't plan has no subject")
    func historySubject() throws {
        #expect(ClassGridStrandPicks.subjects(forArea: "History") == [.geography, .biology])
        #expect(ClassGridStrandPicks.subjects(forArea: "Geometry") == [.geometry])
        #expect(ClassGridStrandPicks.subjects(forArea: "Art").isEmpty)
    }

    /// Moved from the Children view's test (bug hunt 2026-10-17, #46) when By
    /// Strand replaced it.
    @Test("The grid reloads on a mastery mark saved alone, a lesson rename and a strand pick")
    func reloadsOnMarksLessonsAndPicks() throws {
        let notebook = try makeNotebook()
        let avaID = try #require(notebook.ava.id)
        defer { SyncedPreferencesStore.shared.remove(key: UpNextLedger.strandsKeyPrefix + avaID.uuidString) }
        let touched = Touched()
        let center = NotificationCenter.default
        let token = center.addObserver(
            forName: NSManagedObjectContext.didSaveObjectIDsNotification, object: notebook.context, queue: nil
        ) { note in
            let names = ClassGridStrandsView.touched(in: note)
            MainActor.assumeIsolated { touched.seen.append(names) }
        }
        defer { center.removeObserver(token) }

        let mark = CDLessonPresentation(context: notebook.context)
        mark.studentID = avaID.uuidString
        mark.lessonID = try #require(notebook.lines[2].id).uuidString
        mark.state = .proficient
        mark.masteredAt = Date()
        #expect(CoreDataTestHelpers.save(notebook.context))
        notebook.lines[2].name = "Line three"
        #expect(CoreDataTestHelpers.save(notebook.context))
        ClassGridStrandPicks.pick(strand: "Lines", area: "Geometry", for: avaID, name: "Ava", in: notebook.context)

        #expect(touched.seen.count == 3)
        #expect(touched.seen.first == ["LessonPresentation"])
        #expect(touched.seen.dropFirst().first == ["Lesson"])
        #expect(touched.seen.last?.contains("StrandPick") == true)
    }

    private final class Touched {
        var seen: [Set<String>] = []
    }
}
