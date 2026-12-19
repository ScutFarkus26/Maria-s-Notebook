import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

// Work › Board read from real rows (2026-12-18): linked copies in one column
// are one card, the columns follow the rows' status, check-ins and closing
// day, and the kind chips and the search narrow the cards.
@Suite("Work Board")
@MainActor
struct WorkBoardTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        return calendar
    }

    private func at(_ month: Int, _ day: Int, _ hour: Int = 12) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)))
    }

    private struct Fixture {
        let context: NSManagedObjectContext
        let avigail: CDStudent
        let toba: CDStudent
        let lesson: CDLesson
    }

    private func fixture() throws -> Fixture {
        let context = try CoreDataTestHelpers.makeContext()
        return Fixture(
            context: context,
            avigail: CoreDataTestHelpers.seedStudent(in: context, firstName: "Avigail", lastName: "Gold"),
            toba: CoreDataTestHelpers.seedStudent(in: context, firstName: "Toba", lastName: "Fine"),
            lesson: CoreDataTestHelpers.seedLesson(in: context, name: "Long Division", area: "Math")
        )
    }

    @discardableResult
    private func work(
        _ title: String, for student: CDStudent, in fixture: Fixture, kind: WorkKind = .practiceLesson,
        status: WorkStatus = .active, given: Date, assignment: String? = nil
    ) throws -> CDWorkModel {
        let work = CDWorkModel(context: fixture.context)
        work.title = title
        work.studentID = try #require(student.id).uuidString
        work.lessonID = try #require(fixture.lesson.id).uuidString
        work.kind = kind
        work.status = status
        work.assignedAt = given
        work.assignmentID = assignment ?? UUID().uuidString
        return work
    }

    private func board(
        _ fixture: Fixture, filter: ChildrenWorkRules.Filter = .all, search: String = "", now: Date
    ) throws -> WorkBoard {
        let request = CDFetchRequest(CDWorkModel.self)
        let rows = try fixture.context.fetch(request)
        let open = rows.filter(\.status.isOpen)
        let closed = rows.filter(\.status.isClosed)
        return WorkBoard(
            openWork: open, closedWork: closed,
            ownership: WorkOwnership.Reader(covering: open, in: fixture.context),
            closedOwnership: WorkOwnership.Reader(covering: closed, in: fixture.context),
            roster: [fixture.avigail, fixture.toba],
            lessonsByID: [try #require(fixture.lesson.id): fixture.lesson],
            filter: filter, searchText: search, now: now, calendar: calendar
        )
    }

    @Test("Linked copies in one column are one card naming both children")
    func copiesAreOneCard() throws {
        let fixture = try fixture()
        let given = try at(12, 15)
        let title = "Practice: Classification of the Noun"
        try work(title, for: fixture.avigail, in: fixture, given: given, assignment: "a1")
        try work(title, for: fixture.toba, in: fixture, given: given, assignment: "a1")
        #expect(CoreDataTestHelpers.save(fixture.context))

        let cards = try board(fixture, now: try at(12, 17)).cards(in: .justGiven)
        #expect(cards.count == 1)
        #expect(cards.first?.rows.count == 2)
        #expect(cards.first?.children == "Avigail G, Toba F")
        #expect(cards.first?.dateLine?.text.hasPrefix("Given") == true)
    }

    @Test("A copy checked ahead of the other has its own card in its own column")
    func checkedCopySplitsOff() throws {
        let fixture = try fixture()
        let given = try at(12, 15)
        let title = "Practice: Indirect Object"
        let first = try work(title, for: fixture.avigail, in: fixture, given: given, assignment: "a2")
        try work(title, for: fixture.toba, in: fixture, given: given, assignment: "a2")
        CDWorkCheckIn.make(for: first, on: try at(12, 16), status: .completed, in: fixture.context)
        // A scheduled check-in waiting for its day doesn't count.
        CDWorkCheckIn.make(for: first, on: try at(12, 18), in: fixture.context)
        #expect(CoreDataTestHelpers.save(fixture.context))

        let board = try board(fixture, now: try at(12, 17))
        #expect(board.cards(in: .workingOnIt).map(\.children) == ["Avigail G"])
        #expect(board.cards(in: .justGiven).map(\.children) == ["Toba F"])
    }

    @Test("Each status lands in its column, and last week's done work stays off")
    func columnsFollowTheRows() throws {
        let fixture = try fixture()
        try work("Old practice", for: fixture.avigail, in: fixture, given: try at(10, 8))
        try work("Check this", for: fixture.toba, in: fixture, status: .review, given: try at(12, 16))
        let early = try at(12, 1)
        let doneThisWeek = try work("Done Tuesday", for: fixture.avigail, in: fixture, status: .done, given: early)
        doneThisWeek.completedAt = try at(12, 15, 0)
        let doneLastWeek = try work("Done last Friday", for: fixture.toba, in: fixture, status: .done, given: early)
        doneLastWeek.completedAt = try at(12, 11, 0)
        #expect(CoreDataTestHelpers.save(fixture.context))

        let board = try board(fixture, now: try at(12, 17))
        #expect(board.cards(in: .workingOnIt).map(\.title) == ["Old practice"])
        #expect(board.cards(in: .workingOnIt).first?.dateLine?.tone == .late)
        #expect(board.cards(in: .needsACheck).map(\.title) == ["Check this"])
        #expect(board.cards(in: .doneThisWeek).map(\.title) == ["Done Tuesday"])
        #expect(board.cards(in: .doneThisWeek).first?.dateLine?.tone == .done)
        #expect(board.cards(in: .justGiven).isEmpty)
    }

    @Test("Longer work counts its stages")
    func stagesCount() throws {
        let fixture = try fixture()
        try work("Report on whales", for: fixture.avigail, in: fixture, kind: .report, given: try at(12, 1))
        #expect(CoreDataTestHelpers.save(fixture.context))

        let card = try #require(try board(fixture, now: try at(12, 17)).cards(in: .workingOnIt).first)
        #expect(card.count == "1/5 stages")
        #expect(card.kind == .report)
    }

    @Test("The kind chips and the search narrow the cards")
    func filtersNarrowTheBoard() throws {
        let fixture = try fixture()
        let given = try at(12, 1)
        try work("Practice on paper", for: fixture.avigail, in: fixture, given: given)
        try work("Write the definition", for: fixture.toba, in: fixture, kind: .followUpAssignment, given: given)
        #expect(CoreDataTestHelpers.save(fixture.context))
        let now = try at(12, 17)

        #expect(try board(fixture, now: now).cards(in: .workingOnIt).count == 2)
        #expect(try board(fixture, filter: .followUp, now: now).cards(in: .workingOnIt).map(\.title) == [
            "Write the definition"
        ])
        // By child, by lesson, by title.
        #expect(try board(fixture, search: "Avigail", now: now).cards(in: .workingOnIt).map(\.title) == [
            "Practice on paper"
        ])
        #expect(try board(fixture, search: "long division", now: now).cards(in: .workingOnIt).count == 2)
        #expect(try board(fixture, search: "definition", now: now).cards(in: .workingOnIt).map(\.children) == [
            "Toba F"
        ])
        #expect(try board(fixture, filter: .practice, search: "Toba", now: now).cards(in: .workingOnIt).isEmpty)
    }

    @Test("The tick logs the card's rows as Done, the Work page's Done button")
    func tickLogsDone() throws {
        let fixture = try fixture()
        let given = try at(12, 15)
        let one = try work("Practice: Long division", for: fixture.avigail, in: fixture, given: given, assignment: "a3")
        let two = try work("Practice: Long division", for: fixture.toba, in: fixture, given: given, assignment: "a3")
        #expect(CoreDataTestHelpers.save(fixture.context))

        let card = try #require(try board(fixture, now: try at(12, 17)).cards(in: .justGiven).first)
        let status = try #require(WorkBoardRules.Column.doneThisWeek.status)
        try WorkLogService.log(card.rows.map { .init(work: $0, status: status) }, context: fixture.context)
        #expect(one.status == .done)
        #expect(two.status == .done)
        #expect(one.completedAt != nil)
    }
}
