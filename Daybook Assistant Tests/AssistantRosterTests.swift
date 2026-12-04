import AppIntents
import Foundation
import CoreData
import Testing
@testable import Daybook_Assistant

// The grid shows the day's roll, not today's: a child who has since left shows
// on the days she was here, and a record that day always puts a child on it.
@Suite("Assistant roster by day")
@MainActor
struct AssistantRosterTests {

    @Test("A departed child shows through her last day and not after; a record keeps her on its day")
    func departedChild() throws {
        let stack = try AssistantTestSupport.makeStack()
        let context = stack.viewContext
        AssistantTestSupport.student("Ari", "Cedar", in: context)
        let leah = AssistantTestSupport.student("Leah", "Hart", in: context)
        leah.enrollmentStatus = .transferred
        leah.dateWithdrawn = try AssistantTestSupport.day("2026-09-16")
        let late = AssistantTestSupport.student("Noa", "Winter", in: context)
        late.dateStarted = try AssistantTestSupport.day("2026-09-21")
        _ = context.safeSave()

        let model = AssistantTestSupport.viewModel(stack, on: try AssistantTestSupport.day("2026-09-16"))
        #expect(model.rows.map(\.student.firstName) == ["Ari", "Leah"])

        model.load(try AssistantTestSupport.day("2026-09-17"))
        #expect(model.rows.map(\.student.firstName) == ["Ari"])

        // Noa was typed in with a later start date, but a mark on the 17th
        // puts her on that day's roll.
        let record = CDAttendanceRecord(context: context)
        record.studentID = try #require(late.id?.uuidString)
        record.date = try AssistantTestSupport.day("2026-09-17")
        record.status = .present
        _ = context.safeSave()
        model.load()
        #expect(model.rows.map(\.student.firstName) == ["Ari", "Noa"])
    }

    @Test("Siri's close arrival and who's-missing use the grid's roll, not every enrolled child")
    func siriUsesTheGridsRoll() throws {
        let stack = try AssistantTestSupport.makeStack()
        let context = stack.viewContext
        let today = Calendar.current.startOfDay(for: Date())
        let ari = AssistantTestSupport.student("Ari", "Cedar", in: context)
        let leah = AssistantTestSupport.student("Leah", "Hart", in: context)
        leah.enrollmentStatus = .transferred
        leah.dateWithdrawn = today
        let noa = AssistantTestSupport.student("Noa", "Winter", in: context)
        noa.dateStarted = Calendar.current.date(byAdding: .day, value: 7, to: today)
        _ = context.safeSave()

        let session = SiriAttendance(stack: stack, role: .assistant, today: today)
        var day = try AssistantDayRoll.today(in: session)
        let grid = AssistantTestSupport.viewModel(stack, on: today)
        #expect(day.roll.map(\.objectID) == grid.rows.map(\.student.objectID))
        #expect(day.roll.map(\.firstName) == ["Ari", "Leah"])
        #expect(day.unmarked.map(\.firstName) == ["Ari", "Leah"])

        // Closing arrival over that roll marks the two on the grid, never Noa.
        let changed = try session.store.markUnmarkedAbsent(for: today, students: day.roll)
        #expect(Set(changed.map(\.studentID)) == Set([ari, leah].compactMap { $0.id?.uuidString }))
        _ = context.safeSave()
        day = try AssistantDayRoll.today(in: session)
        #expect(day.unmarked.isEmpty)
        #expect(!day.roll.contains(noa))
    }

    // Logic-break sweep 2026-09-29, F11. The notebook's dedup folds a child
    // synced twice; the Assistant's grid and Siri showed both.
    @Test("The roll shows a child synced twice once")
    func duplicatesShowOnce() throws {
        let stack = try AssistantTestSupport.makeStack()
        let context = stack.viewContext
        AssistantTestSupport.student("Ari", "Cedar", in: context)
        let maya = AssistantTestSupport.student("Maya", "Stone", in: context)
        let copy = AssistantTestSupport.student("Maya", "Stone", in: context)
        copy.id = maya.id
        _ = context.safeSave()

        let model = AssistantTestSupport.viewModel(stack)
        #expect(model.rows.map(\.student.firstName) == ["Ari", "Maya"])
        #expect(SiriHost.roster(in: context).map(\.firstName) == ["Ari", "Maya"])
    }
}

// Siri's App Shortcut phrases and sound-alike names (bug hunt 2026-10-20 review, item 4).
@Suite("Assistant sound-alike names")
@MainActor
struct AssistantSoundAlikeNamesTests {

    private let stack: CoreDataStack

    init() throws {
        stack = try AssistantTestSupport.makeStack()
    }

    private var context: NSManagedObjectContext { stack.viewContext }

    // MARK: - 4 Sound-alike names as synonyms

    @Test("Sound-alike first names carry each other's spelling, so a phrase finds both and Siri asks")
    func soundAlikeSynonyms() throws {
        let saraK = AssistantTestSupport.student("Sara", "Klein", in: context)
        let sarahA = AssistantTestSupport.student("Sarah", "Adler", in: context)
        let sarahB = AssistantTestSupport.student("Sarah", "Brook", in: context)
        let maya = AssistantTestSupport.student("Maya", "Stone", in: context)
        #expect(context.safeSave())

        let ids = [saraK, sarahA, sarahB, maya].compactMap(\.id)
        let entities = StudentEntityQuery.entities(for: ids, in: context)
        func synonyms(_ student: CDStudent) throws -> [String] {
            let entity = try #require(entities.first { $0.id == student.id })
            return entity.displayRepresentation.synonyms.map { String(localized: $0) }
        }

        #expect(try synonyms(saraK) == ["Sara", "Sara K", "Sarah"])
        // The other Sarah's spelling is her own: nothing more to add.
        #expect(try synonyms(sarahA) == ["Sarah", "Sarah A", "Sara"])
        #expect(try synonyms(sarahB) == ["Sarah", "Sarah B", "Sara"])
        #expect(try synonyms(maya) == ["Maya", "Maya S"])
    }

    @Test("Names that only look alike get nothing: Bet and Beth sound different")
    func lookAlikesGetNothing() throws {
        let bet = AssistantTestSupport.student("Bet", "Ross", in: context)
        let beth = AssistantTestSupport.student("Beth", "Cole", in: context)
        #expect(context.safeSave())

        let entities = StudentEntityQuery.entities(for: [bet, beth].compactMap(\.id), in: context)
        let synonyms = Dictionary(uniqueKeysWithValues: entities.map { entity in
            (entity.firstName, entity.displayRepresentation.synonyms.map { String(localized: $0) })
        })
        #expect(synonyms["Bet"] == ["Bet", "Bet R"])
        #expect(synonyms["Beth"] == ["Beth", "Beth C"])
    }
}
