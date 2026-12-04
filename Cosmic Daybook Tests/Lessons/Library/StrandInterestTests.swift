import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Cultural strands children ask for (plan "Library essentials", Step 6):
/// asks are the existing Mark ready (Inbox plans), a strand is open to those
/// who heard the key story that opens it, steps that share one file count
/// once, and Plan group puts the askers on one plan.
@Suite("Open strands")
@MainActor
struct StrandInterestTests {

    // MARK: - Pure

    private func lesson(
        _ id: String, story: Bool = false, parent: String? = nil, needs: [String] = [],
        file: (String, String)? = nil
    ) -> StrandInterest.Lesson {
        StrandInterest.Lesson(
            id: id, name: "Lesson \(id)", isStory: story, parentStoryID: parent, prerequisiteIDs: needs,
            pages: file.map { StrandInterest.Pages(attachmentID: $0.0, fileName: $0.1) }
        )
    }

    private let roster = ["A": "Ari", "B": "Bea", "C": "Cy", "D": "Dov", "E": "Eli"]

    @Test("Asks, the group, later asks and who a story opens a strand to")
    func asksAndOpenTo() {
        let input = StrandInterest.Input(
            area: "Biology",
            strands: [
                .init(name: "Stories", lessons: [lesson("S1", story: true)]),
                .init(name: "Botany", lessons: [lesson("L1", needs: ["S1"]), lesson("L2"), lesson("L3")]),
                .init(name: "Ecology", lessons: [lesson("E1"), lesson("E2")])
            ],
            roster: roster,
            had: ["S1": ["A", "B", "C"], "L1": ["A", "B", "C", "D", "E"], "E1": ["A"]],
            asked: ["L2": ["A", "B", "D"], "L3": ["C", "A", "Z"]]
        )
        let board = StrandInterest.board(input)

        #expect(board.keyStories.map(\.lesson.id) == ["S1"])
        #expect(board.keyStories.first?.line == "Given to 3 of 5 · opens Botany")
        #expect(board.cards.map(\.strand) == ["Botany", "Ecology"], "a strand of only key stories is no card")

        let botany = board.cards[0]
        #expect(botany.lessonCount == 3)
        #expect(botany.askers.map(\.name) == ["Ari", "Bea", "Cy", "Dov"], "Z isn't in the class")
        #expect(botany.groupLesson?.id == "L2", "the earliest asked lesson")
        #expect(botany.group.map(\.name) == ["Ari", "Bea", "Dov"])
        #expect(botany.laterAsks.map(\.child.name) == ["Cy"], "Ari asked for both and is in the group")
        #expect(botany.openTo == 3, "those who heard the story the strand needs")
        #expect(botany.notHeard.map(\.name) == ["Dov"])
        #expect(botany.statusLine == "Open to 3 · 1 hasn't heard the story: offer it first")
        #expect(botany.planTitle == "Plan group of 3")
        #expect(botany.laterLine == "Also asked: Cy for Lesson L3")

        let ecology = board.cards[1]
        #expect(ecology.openTo == 5, "no story opens it: the whole class")
        #expect(ecology.askers.isEmpty)
        #expect(ecology.planTitle == nil)
        #expect(ecology.statusLine == "Open to 5 · Lesson E1 first", "only Ari has had E1")
        #expect(ecology.addTarget?.id == "E1")
    }

    @Test("A story opens a strand by a parent-story link or by being filed in it")
    func storyLinks() {
        let input = StrandInterest.Input(
            area: "History",
            strands: [
                .init(name: "Timeline", lessons: [lesson("K1", story: true), lesson("T1")]),
                .init(name: "Early humans", lessons: [lesson("H1", story: true, parent: "K2"), lesson("H2")]),
                .init(name: "Stories", lessons: [lesson("K2", story: true)])
            ],
            roster: roster,
            had: ["K1": ["A", "B"], "K2": ["A"]],
            asked: ["T1": ["A"], "H2": ["E"]]
        )
        let board = StrandInterest.board(input)
        #expect(board.keyStories.map(\.lesson.id) == ["K1", "K2"], "a child story is no key story")
        let timeline = board.cards[0]
        #expect(timeline.lessonCount == 1, "the key story itself isn't one of its lessons")
        #expect(timeline.openTo == 2)
        #expect(timeline.statusLine == "Open to 2 · one more ask makes a group")
        #expect(timeline.planTitle == "Plan for Ari")
        let early = board.cards[1]
        #expect(early.lessonCount == 2, "a child story is a lesson of its strand")
        #expect(early.openTo == 1)
        #expect(early.notHeard.map(\.name) == ["Eli"])
        #expect(board.keyStories[1].opens == ["Early humans"])
    }

    @Test("Steps that share one file are one step, by file record or file name; no pages never joins")
    func stepsShareFiles() {
        let lessons = [
            lesson("1", file: ("F1", "Family.pdf")),
            lesson("2", file: ("F1", "Family.pdf")),
            lesson("3", file: ("F9", "family.PDF")),
            lesson("4"),
            lesson("5"),
            lesson("6", file: ("F2", "Kingdom.pdf")),
            lesson("7", file: ("F3", "")),
            lesson("8", file: ("F1", "Family.pdf"))
        ]
        let steps = StrandInterest.steps(lessons)
        #expect(steps.map { $0.map(\.id) } == [["1", "2", "3"], ["4"], ["5"], ["6"], ["7"], ["8"]])
        #expect(StrandInterest.countLine(lessons: 51, steps: 10) == "51 lessons → about 10 steps")
        #expect(StrandInterest.countLine(lessons: 7, steps: 7) == "7 lessons")
        #expect(StrandInterest.countLine(lessons: 1, steps: 1) == "1 lesson")
    }

    @Test("The open strands choice is saved and read back")
    func sourceRoundTrip() {
        let source = LibrarySource.openStrands(area: "Biology")
        #expect(LibrarySource(storageValue: source.storageValue) == source)
        #expect(source.area == "Biology")
        #expect(StrandInterest.isCultural(" geography "))
        #expect(!StrandInterest.isCultural("Math"))
    }

    // MARK: - From the notebook

    private struct Notebook {
        let context: NSManagedObjectContext
        let story: CDLesson
        let leaf: [CDLesson]
        let note: CDLesson
        let merged: CDLesson
        let children: [CDStudent]
        var lessons: [CDLesson] { [story, note, merged] + leaf }
        var roster: [String: String] {
            Dictionary(uniqueKeysWithValues: children.compactMap { child in
                child.id.map { ($0.uuidString, child.firstName) }
            })
        }
    }

    /// A Biology album: a key story, a Leaf strand of four lessons (the
    /// first needs the story; the middle two share one PDF), a note for you
    /// and a merged-away lesson in the strand; four children, two of whom
    /// heard the story.
    private func makeNotebook() throws -> Notebook {
        let context = try CoreDataTestHelpers.makeContext()
        func seed(_ name: String, _ strand: String, _ order: Int64) -> CDLesson {
            let lesson = CoreDataTestHelpers.seedLesson(in: context, name: name, area: "Biology", sequence: strand)
            lesson.orderInSequence = order
            return lesson
        }
        let story = seed("The Coming of Life", "Great Stories", 0)
        story.lessonFormat = .story
        let leaf = [
            seed("Parts of the leaf", "Leaf", 1), seed("Leaf shapes", "Leaf", 2),
            seed("Leaf margins", "Leaf", 3), seed("Function of the leaf", "Leaf", 4)
        ]
        leaf[0].prerequisiteLessonUUIDs = [try #require(story.id)]
        let note = seed("Notes on the leaf work", "Leaf", 0)
        note.isTeacherNote = true
        let merged = seed("Leaf shape", LessonRetirement.strandName, 0)
        for lesson in leaf[1...2] {
            let file = CDLessonAttachment(context: context)
            file.fileName = "Leaf shapes and margins — remade album pages.pdf"
            file.fileType = "pdf"
            file.attachedAt = Date()
            file.scope = .lesson
            file.lesson = lesson
        }
        let children = ["Ari", "Bea", "Cy", "Dov"].map {
            CoreDataTestHelpers.seedStudent(in: context, firstName: $0, lastName: "Stone", level: .upper)
        }
        let ids = children.compactMap(\.id)
        _ = PresentationFactory.makePresented(
            lessonID: try #require(story.id), studentIDs: Array(ids.prefix(2)), context: context
        )
        _ = PresentationFactory.makePresented(lessonID: try #require(leaf[0].id), studentIDs: ids, context: context)
        #expect(CoreDataTestHelpers.save(context))
        return Notebook(context: context, story: story, leaf: leaf, note: note, merged: merged, children: children)
    }

    @Test("The notebook's asks, open-to and shared pages reach the board; notes and merged lessons don't")
    func readsTheNotebook() throws {
        let notebook = try makeNotebook()
        let ids = notebook.children.compactMap(\.id)
        // Two separate Mark ready calls: two Inbox plans for one lesson.
        let asked = try #require(notebook.leaf[1].id)
        try UpNextReadyWriter.markReady(lessonID: asked, children: [ids[0]], context: notebook.context)
        try UpNextReadyWriter.markReady(lessonID: asked, children: [ids[3]], context: notebook.context)
        // A planned (dated) plan is not an ask.
        let dated = PresentationFactory.makeDraft(
            lessonID: try #require(notebook.leaf[3].id), studentIDs: [ids[2]], context: notebook.context
        )
        dated.scheduledFor = Date()
        #expect(CoreDataTestHelpers.save(notebook.context))

        let input = LibraryModel.interestInput(
            area: "Biology", lessons: notebook.lessons, roster: notebook.roster, in: notebook.context
        )
        let board = StrandInterest.board(input)
        #expect(board.keyStories.map(\.lesson.name) == ["The Coming of Life"])
        #expect(board.keyStories.first?.line == "Given to 2 of 4 · opens Leaf")
        let leaf = try #require(board.cards.first { $0.strand == "Leaf" })
        #expect(leaf.lessonCount == 4, "the note for you and the merged lesson aren't counted")
        #expect(leaf.stepCount == 3, "the two lessons sharing one PDF are one step")
        #expect(leaf.countLine == "4 lessons → about 3 steps")
        #expect(leaf.askers.map(\.name) == ["Ari", "Dov"])
        #expect(leaf.groupLesson?.name == "Leaf shapes")
        #expect(leaf.openTo == 2)
        #expect(leaf.notHeard.map(\.name) == ["Dov"])
        #expect(!board.cards.contains { $0.strand == LessonRetirement.strandName })

        // The library's own list of the strand says the same.
        let model = LibraryModel()
        model.roster = notebook.roster
        model.loadContent(for: .strand(area: "Biology", name: "Leaf"), lessons: notebook.lessons, in: notebook.context)
        #expect(model.content?.countLine == "4 lessons → about 3 steps · 1 note for you")
        model.loadContent(for: .openStrands(area: "Biology"), lessons: notebook.lessons, in: notebook.context)
        #expect(model.interest?.cards.first { $0.strand == "Leaf" }?.group.count == 2)
        #expect(model.content == nil)
    }

    @Test("Plan group puts the children who asked on one plan, folding the other ask into it")
    func planGroupGathers() throws {
        let notebook = try makeNotebook()
        let ids = notebook.children.compactMap(\.id)
        let lessonID = try #require(notebook.leaf[1].id)
        try UpNextReadyWriter.markReady(lessonID: lessonID, children: [ids[0]], context: notebook.context)
        try UpNextReadyWriter.markReady(lessonID: lessonID, children: [ids[3]], context: notebook.context)
        func inboxPlans() -> [CDLessonAssignment] {
            PresentationPlanner.waitingPlans(lessonID: lessonID, in: notebook.context).filter { $0.scheduledFor == nil }
        }
        #expect(inboxPlans().count == 2)

        let group = Set([ids[0], ids[3]].map(\.uuidString))
        let plan = try #require(StrandGroupPlanner.planGroup(lessonID: lessonID, children: group, in: notebook.context))
        #expect(Set(plan.studentIDs) == group)
        #expect(inboxPlans().count == 1, "the other ask was folded into the group's plan")
        #expect(plan.scheduledFor == nil, "it stays in the Inbox until Danny gives it a day")

        // Asked again: the same plan comes back, nothing new.
        let again = try #require(
            StrandGroupPlanner.planGroup(lessonID: lessonID, children: group, in: notebook.context)
        )
        #expect(again.objectID == plan.objectID)
        #expect(inboxPlans().count == 1)

        // The board still reads them as asking, now one group.
        let input = LibraryModel.interestInput(
            area: "Biology", lessons: notebook.lessons, roster: notebook.roster, in: notebook.context
        )
        #expect(StrandInterest.board(input).cards.first { $0.strand == "Leaf" }?.group.count == 2)
    }

    @Test("Add a child marks the lesson ready through Mark ready, once")
    func addChild() throws {
        let notebook = try makeNotebook()
        let ids = notebook.children.compactMap(\.id)
        let lessonID = try #require(notebook.leaf[2].id)
        let first = StrandGroupPlanner.markReady(
            lessonID: lessonID, lessonName: "Leaf margins", children: [ids[1]], names: notebook.roster,
            in: notebook.context
        )
        #expect(first == "Bea asked for Leaf margins.")
        let again = StrandGroupPlanner.markReady(
            lessonID: lessonID, lessonName: "Leaf margins", children: [ids[1]], names: notebook.roster,
            in: notebook.context
        )
        #expect(again == "Already asked for Leaf margins.")
        let asks = LibraryModel.asks(
            lessonIDs: [lessonID.uuidString], roster: Set(notebook.roster.keys), in: notebook.context
        )
        #expect(asks[lessonID.uuidString] == [ids[1].uuidString])
    }
}
