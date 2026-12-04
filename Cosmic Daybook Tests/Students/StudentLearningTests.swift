import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The Learning tab's rules (students essentials 2026-12-04, item 17): a
/// square from her rung, the strand's Up next, the line under the squares,
/// the overdue rule, the This year / All 3 years filter, the accessibility
/// label, and a child-scoped load that gives the classroom snapshot's cells.
@Suite("Learning tab")
@MainActor
struct StudentLearningTests {

    private let student = UUID()
    private let calendar = Calendar(identifier: .gregorian)

    private func day(_ year: Int, _ month: Int, _ dayOfMonth: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: dayOfMonth, hour: 10)) ?? Date()
    }

    /// 2026–27, from Aug 1.
    private var thisYear: DateRange { DateRange(start: day(2026, 8, 1), end: day(2027, 8, 1)) }
    /// 2024–27.
    private var cycle: DateRange { DateRange(start: day(2024, 8, 1), end: day(2027, 8, 1)) }

    private func lessons(_ names: [String], area: String = "Math", sequence: String = "Fractions")
        -> [CurriculumLessonRef] {
        names.enumerated().map { index, name in
            CurriculumLessonRef(
                id: UUID(), name: name, area: area, sequence: sequence, section: "",
                orderInSequence: index, sortIndex: index, greatLessonRaw: nil, isStory: false, isKeyLesson: false
            )
        }
    }

    private func cell(_ lesson: CurriculumLessonRef, _ state: ChecklistDisplayStatus, given: Date? = nil)
        -> (UUID, CurriculumCell) {
        var cell = CurriculumCell(studentID: student, lessonID: lesson.id)
        cell.state = state
        cell.lastPresented = given
        cell.lastActivity = given
        return (lesson.id, cell)
    }

    private func input(
        _ lessons: [CurriculumLessonRef],
        cells: [(UUID, CurriculumCell)],
        pick: UUID? = nil,
        followUps: [UUID: PresentationFollowUpAction] = [:],
        presentations: [CurriculumPresentationRef] = []
    ) -> StudentLearningBuilder.Input {
        StudentLearningBuilder.Input(
            lessons: lessons, cells: Dictionary(cells, uniquingKeysWith: { first, _ in first }),
            presentations: presentations, upNextLessonID: pick, followUps: followUps,
            thisYear: thisYear, cycle: cycle
        )
    }

    private func strand(_ input: StudentLearningBuilder.Input, schoolDays: Int = 1) throws -> LearningStrand {
        try #require(StudentLearningBuilder.strands(input, schoolDaysSince: { _ in schoolDays }).first)
    }

    // MARK: - Squares

    @Test("A square is the Class Grid's rung: mastered, given (presented to reviewing), else not yet")
    func squareFromRung() {
        #expect(LearningStepState(rung: .mastered) == .mastered)
        for rung in [ChecklistDisplayStatus.presented, .practicing, .reviewing] {
            #expect(LearningStepState(rung: rung) == .given)
        }
        for rung in [ChecklistDisplayStatus.notReady, .ready, .planned] {
            #expect(LearningStepState(rung: rung) == .notYet)
        }
    }

    @Test("Up next is the first lesson not given, once she has started")
    func upNextIsFirstNotGiven() throws {
        let chain = lessons(["Halves", "Thirds", "Quarters", "Equivalence", "Adding"])
        let built = try strand(input(chain, cells: [
            cell(chain[0], .mastered), cell(chain[1], .practicing), cell(chain[2], .presented)
        ]))
        #expect(built.steps.map(\.state) == [.mastered, .given, .given, .upNext, .notYet])
        #expect(built.masteredCount == 1)
        #expect(built.practicingCount == 2)
        #expect(built.line == "Next: Equivalence")

        // A lesson skipped is the next one, as `SequenceStanding.nextLesson` reads it.
        let skipped = try strand(input(chain, cells: [cell(chain[0], .mastered), cell(chain[2], .presented)]))
        #expect(skipped.steps.map(\.state) == [.mastered, .upNext, .given, .notYet, .notYet])
    }

    @Test("Her Up next pick marks its lesson, \"in the line\"; a strand not started has none without one")
    func upNextPick() throws {
        let chain = lessons(["Halves", "Thirds", "Quarters", "Equivalence"])
        let picked = try strand(input(chain, cells: [cell(chain[0], .mastered), cell(chain[1], .practicing)],
                                      pick: chain[2].id))
        #expect(picked.steps.map(\.state) == [.mastered, .given, .upNext, .notYet])
        #expect(picked.line == "Next: Quarters · in the line")
        #expect(picked.holdsUpNextPick)

        let untouched = try strand(input(chain, cells: []))
        #expect(untouched.steps.allSatisfy { $0.state == .notYet })
        #expect(untouched.line == "Not started")
        #expect(!untouched.isStarted)

        let firstPicked = try strand(input(chain, cells: [], pick: chain[0].id))
        #expect(firstPicked.steps.map(\.state) == [.upNext, .notYet, .notYet, .notYet])
        #expect(firstPicked.line == "Next: Halves · in the line")
    }

    @Test("The line: practicing with a follow-up, practicing with nothing left to give, all mastered")
    func practicingAndFinishedLines() throws {
        let chain = lessons(["Long multiplication", "Checkerboard"], sequence: "Multiplication")
        let watching = try strand(input(chain, cells: [cell(chain[0], .practicing)],
                                        followUps: [chain[0].id: .watchWork]))
        #expect(watching.line == "Practicing Long multiplication · watching")

        let noFollowUp = try strand(input(chain, cells: [cell(chain[0], .practicing)]))
        #expect(noFollowUp.line == "Next: Checkerboard")

        let allGiven = try strand(input(chain, cells: [cell(chain[0], .mastered), cell(chain[1], .reviewing)]))
        #expect(allGiven.line == "Practicing Checkerboard")

        let done = try strand(input(chain, cells: [cell(chain[0], .mastered), cell(chain[1], .mastered)]))
        #expect(done.line == "All 2 mastered")
        #expect(done.isFinished)
    }

    // MARK: - Overdue

    @Test("Overdue: five school days since her last lesson in the strand, the next not given")
    func overdueRule() throws {
        let chain = lessons(["Types of triangles", "Congruence"], area: "Geometry", sequence: "Triangles")
        let given = [cell(chain[0], .presented, given: day(2026, 11, 20))]
        let four = try strand(input(chain, cells: given), schoolDays: 4)
        #expect(!four.isOverdue)
        let five = try strand(input(chain, cells: given), schoolDays: 5)
        #expect(five.isOverdue)
        #expect(five.line == "Next: Congruence · 5 school days since last")
        let nine = try strand(input(chain, cells: given, pick: chain[1].id), schoolDays: 9)
        #expect(nine.line == "Next: Congruence · 9 school days since last · in the line")

        // An undated lesson (previously presented) can't be overdue; nor a strand with nothing left to give.
        let undated = try strand(input(chain, cells: [cell(chain[0], .presented)]), schoolDays: 30)
        #expect(!undated.isOverdue)
        let allGiven = try strand(
            input(chain, cells: [cell(chain[0], .mastered, given: day(2026, 9, 1)),
                                 cell(chain[1], .presented, given: day(2026, 9, 2))]),
            schoolDays: 30
        )
        #expect(!allGiven.isOverdue)

        // A strand last given in an earlier school year is resting, not overdue.
        let lastYear = try strand(
            input(chain, cells: [cell(chain[0], .presented, given: day(2026, 3, 10))]),
            schoolDays: 150
        )
        #expect(!lastYear.isOverdue)
    }

    // MARK: - Accessibility

    @Test("A strand's accessibility label says the counts and the line in words")
    func accessibilityLabel() throws {
        let names = ["Halves", "Thirds", "Quarters", "Fifths", "Sixths", "Sevenths", "equivalence", "Adding", "Taking"]
        let chain = lessons(names)
        var cells = (0..<4).map { cell(chain[$0], .mastered) }
        cells += [cell(chain[4], .practicing), cell(chain[5], .presented)]
        let built = try strand(input(chain, cells: cells))
        #expect(built.accessibilityLabel == "Fractions, Math: 4 of 9 mastered, 2 practicing. Next: equivalence.")

        let overdue = try strand(input(chain, cells: cells.map { id, cell in
            var dated = cell
            dated.lastPresented = day(2026, 11, 20)
            return (id, dated)
        }), schoolDays: 9)
        #expect(overdue.accessibilityLabel == "Fractions, Math: 4 of 9 mastered, 2 practicing. "
            + "Overdue. Next: equivalence, 9 school days since the last lesson.")

        let untouched = try strand(input(chain, cells: []))
        #expect(untouched.accessibilityLabel == "Fractions, Math: 0 of 9 mastered. Not started.")
    }

    // MARK: - This year / All 3 years

    @Test("This year shows strands touched this year, under way, or holding her pick; squares never change")
    func scopeFilter() {
        func make(_ sequence: String) -> [CurriculumLessonRef] {
            lessons(["\(sequence) 1", "\(sequence) 2"], sequence: sequence)
        }
        let underway = make("Under way")      // started two years ago, not finished
        let doneLast = make("Done last year")  // finished last year
        let doneNow = make("Done this year")   // finished this year
        let notStarted = make("Not started")
        let picked = make("Picked")            // not started, her Up next pick
        var cells = [cell(underway[0], .mastered, given: day(2024, 10, 1))]
        cells += [
            cell(doneLast[0], .mastered, given: day(2025, 10, 1)), cell(doneLast[1], .mastered, given: day(2025, 11, 1))
        ]
        cells += [
            cell(doneNow[0], .mastered, given: day(2025, 10, 1)), cell(doneNow[1], .mastered, given: day(2026, 10, 1))
        ]
        let all = underway + doneLast + doneNow + notStarted + picked
        let summary = StudentLearningBuilder.summary(
            input(all, cells: cells, pick: picked[0].id), schoolDaysSince: { _ in 1 }
        )
        #expect(summary.strands(in: .allYears).count == 5)
        #expect(Set(summary.strands(in: .thisYear).map(\.sequence)) == ["Under way", "Done this year", "Picked"])
        // A lesson mastered two years ago still draws mastered in This year.
        let underwayNow = summary.strands(in: .thisYear).first { $0.sequence == "Under way" }
        #expect(underwayNow?.steps.map(\.state) == [.mastered, .upNext])
    }

    @Test("Recent lessons: this year's, or the cycle's; newest first, undated kept for All past lessons")
    func givenFilter() throws {
        let chain = lessons(["Now", "Last year", "Long ago", "No date"])
        func given(_ lesson: CurriculumLessonRef, _ date: Date?, group: Int = 1) -> CurriculumPresentationRef {
            CurriculumPresentationRef(
                id: UUID(), lessonID: lesson.id, studentIDs: [student] + (1..<group).map { _ in UUID() },
                presentedAt: date, confirmedStudentIDs: []
            )
        }
        let presentations = [
            given(chain[3], nil), given(chain[2], day(2023, 3, 1)), given(chain[0], day(2026, 12, 2), group: 4),
            given(chain[1], day(2025, 9, 9))
        ]
        let summary = StudentLearningBuilder.summary(
            input(chain, cells: [], presentations: presentations), schoolDaysSince: { _ in 1 }
        )
        #expect(summary.given.map(\.name) == ["Now", "Last year", "Long ago", "No date"])
        #expect(summary.given(in: .thisYear).map(\.name) == ["Now"])
        #expect(summary.given(in: .allYears).map(\.name) == ["Now", "Last year"])
        let now = try #require(summary.given.first)
        #expect(now.detail(today: day(2026, 12, 4), calendar: calendar) == "Math · Dec 2 · group of 4")
        #expect(summary.given.last?.detail(today: day(2026, 12, 4), calendar: calendar)
            == "Math · no date on file · one-on-one")
    }
}

/// The Learning tab read from a store.
@Suite("Learning tab: loaded from the store")
@MainActor
struct StudentLearningStoreTests {

    @Test("Her scoped snapshot gives the classroom snapshot's cells, linked copies and practice included")
    func scopedSnapshotMatchesClassroom() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let (mayaID, halvesID) = try seedLinkedCopies(in: context)

        let scoped = ClassGridEngine.cells(
            for: mayaID, input: CurriculumMapLoader.snapshot(forStudent: mayaID, in: context)
        )
        let classroom = ClassGridEngine.cells(for: mayaID, input: CurriculumMapLoader.snapshot(in: context))
        #expect(!classroom.isEmpty)
        #expect(Set(scoped.keys) == Set(classroom.keys))
        for (lessonID, expected) in classroom {
            let got = scoped[lessonID]
            #expect(got?.state == expected.state)
            #expect(got?.practiceCount == expected.practiceCount)
            #expect(got?.lastPresented == expected.lastPresented)
            #expect(got?.lastActivity == expected.lastActivity)
            #expect(Set(got?.evidence.workIDs ?? []) == Set(expected.evidence.workIDs))
        }
        #expect(scoped[halvesID]?.state == .reviewing)
    }

    /// Maya and Ben given Halves together, with linked copies of its work
    /// (hers closed, Ben's open); Ben given Thirds, with her own practiced
    /// work on it; a shared Bridge row Ben owns naming her.
    private func seedLinkedCopies(in context: NSManagedObjectContext) throws -> (maya: UUID, halves: UUID) {
        let maya = CoreDataTestHelpers.seedStudent(in: context, firstName: "Maya", lastName: "Sela")
        let ben = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ben", lastName: "Ross")
        let mayaID = try #require(maya.id)
        let benID = try #require(ben.id)
        let halves = CoreDataTestHelpers.seedLesson(in: context, name: "Halves", sequence: "Fractions")
        let thirds = CoreDataTestHelpers.seedLesson(in: context, name: "Thirds", sequence: "Fractions")
        let bridge = CoreDataTestHelpers.seedLesson(in: context, name: "Bridge", area: "Geometry", sequence: "Shapes")
        let halvesID = try #require(halves.id)
        _ = PresentationFactory.makePresented(lessonID: halvesID, studentIDs: [mayaID, benID], context: context)
        _ = PresentationFactory.makePresented(
            lessonID: try #require(thirds.id), studentIDs: [benID], context: context
        )
        // Linked copies: each names both, each owned by one; hers is closed, Ben's open.
        linkedCopies(of: halvesID, for: [mayaID, benID], assignment: UUID().uuidString, in: context)
        // Older copies with no assignment stamped, read by the guess.
        let quarters = CoreDataTestHelpers.seedLesson(in: context, name: "Quarters", sequence: "Fractions")
        linkedCopies(of: try #require(quarters.id), for: [mayaID, benID], assignment: nil, in: context)
        // A shared project row Ben owns, naming her, and practice on her own work.
        let shared = CoreDataTestHelpers.seedWorkModel(
            in: context, title: "Bridge model", studentID: benID, lessonID: try #require(bridge.id)
        )
        shared.isSharedRow = true
        let participant = CDWorkParticipantEntity(context: context)
        participant.studentID = mayaID.uuidString
        shared.addToParticipants(participant)
        let own = CoreDataTestHelpers.seedWorkModel(
            in: context, title: "Thirds practice", studentID: mayaID, lessonID: try #require(thirds.id)
        )
        let practice = CDWorkCheckIn(context: context)
        practice.workID = try #require(own.id).uuidString
        practice.date = Date()
        practice.status = .completed
        practice.purpose = PracticeCheckIns.purpose
        #expect(CoreDataTestHelpers.save(context))
        return (mayaID, halvesID)
    }

    /// One copy of the lesson's work per child, each naming them all, made
    /// together: the first child's closed, the rest open.
    private func linkedCopies(
        of lessonID: UUID, for children: [UUID], assignment: String?, in context: NSManagedObjectContext
    ) {
        let madeAt = Date()
        for (index, owner) in children.enumerated() {
            let copy = CoreDataTestHelpers.seedWorkModel(
                in: context, title: "Linked work", studentID: owner, lessonID: lessonID
            )
            copy.assignmentID = assignment
            copy.createdAt = madeAt
            copy.status = index == 0 ? .done : .active
            for named in children {
                let participant = CDWorkParticipantEntity(context: context)
                participant.studentID = named.uuidString
                copy.addToParticipants(participant)
            }
        }
    }

    @Test("Loaded from the store: a planned lesson not given yet is the strand's Up next")
    func loadedFromStore() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let maya = CoreDataTestHelpers.seedStudent(in: context, firstName: "Maya", lastName: "Sela")
        let mayaID = try #require(maya.id)
        let chain = (0..<4).map { index in
            let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Chain \(index)", sequence: "Chains")
            lesson.orderInSequence = Int64(index)
            return lesson
        }
        let given = PresentationFactory.makePresented(
            lessonID: try #require(chain[0].id), studentIDs: [mayaID], context: context
        )
        let row = CDLessonPresentation(context: context)
        row.studentID = mayaID.uuidString
        row.lessonID = try #require(chain[0].id).uuidString
        row.presentationID = given.id?.uuidString
        row.state = .presented
        row.presentedAt = given.presentedAt
        row.followUpActionRaw = PresentationFollowUpAction.watchWork.rawValue
        _ = PresentationFactory.makeDraft(lessonID: try #require(chain[1].id), studentIDs: [mayaID], context: context)
        #expect(CoreDataTestHelpers.save(context))

        let summary = StudentLearningLoader.load(
            studentID: mayaID, upNextLessonID: nil, in: context, startMonth: 8, startDay: 1
        )
        let chains = try #require(summary.strands.first { $0.sequence == "Chains" })
        // The first lesson not given, though it waits in the Inbox: the strand
        // sheet's timeline marks it Planned and the lesson after it Next.
        #expect(chains.steps.map(\.state) == [.given, .upNext, .notYet, .notYet])
        #expect(chains.line == "Practicing Chain 0 · watching")
        #expect(summary.given.map(\.name) == ["Chain 0"])
        #expect(summary.given(in: .thisYear).count == 1)
    }
}
