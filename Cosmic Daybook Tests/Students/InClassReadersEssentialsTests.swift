import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Readers that went by the stored status alone now read the one "has she
/// left?" rule (`CDStudent.hasLeft(by:)`, students essentials 2026-12-03,
/// item 5): a child recorded as leaving on Friday is still in the class until
/// then, and one whose last day has passed is out.
@Suite("In-class readers: students essentials")
@MainActor
struct InClassReadersEssentialsTests {

    private struct Roster {
        let context: NSManagedObjectContext
        let here: CDStudent
        let leavingLater: CDStudent
        let gone: CDStudent
        let now: Date
    }

    private func seed() throws -> Roster {
        let context = try CoreDataTestHelpers.makeContext()
        let now = try CoreDataTestHelpers.day("2026-12-02")
        let here = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada", lastName: "Here")
        let leavingLater = CoreDataTestHelpers.seedStudent(
            in: context, firstName: "Bea", lastName: "Friday", enrollmentStatus: .withdrawn,
            dateWithdrawn: try CoreDataTestHelpers.day("2026-12-04")
        )
        let gone = CoreDataTestHelpers.seedStudent(
            in: context, firstName: "Cai", lastName: "Gone", enrollmentStatus: .transferred,
            dateWithdrawn: try CoreDataTestHelpers.day("2026-11-20")
        )
        #expect(CoreDataTestHelpers.save(context))
        return Roster(context: context, here: here, leavingLater: leavingLater, gone: gone, now: now)
    }

    @Test("Spotlight keeps a child until her last day and drops her after it")
    func spotlightFollowsTheLastDay() throws {
        let roster = try seed()
        let ids = Set(SpotlightIndexer.loadSnapshot(
            in: roster.context, hiddenStudentNames: [], now: roster.now
        ).studentIDs)
        #expect(ids.contains(try #require(roster.here.id)))
        #expect(ids.contains(try #require(roster.leavingLater.id)))
        #expect(!ids.contains(try #require(roster.gone.id)))

        let afterFriday = Set(SpotlightIndexer.loadSnapshot(
            in: roster.context, hiddenStudentNames: [], now: try CoreDataTestHelpers.day("2026-12-07")
        ).studentIDs)
        #expect(!afterFriday.contains(try #require(roster.leavingLater.id)))
    }

    @Test("Today's former-student lookup holds only children who have left")
    func followUpDepartedLookup() throws {
        let roster = try seed()
        let everyone = roster.context.safeFetch(CDFetchRequest(CDStudent.self))

        let today = TodayFollowUpLoader.departedStudents(in: everyone, now: roster.now)
        let goneID = try #require(roster.gone.id), leavingID = try #require(roster.leavingLater.id)
        #expect(Set(today.keys) == [goneID])

        let afterFriday = TodayFollowUpLoader.departedStudents(
            in: everyone, now: try CoreDataTestHelpers.day("2026-12-07")
        )
        #expect(Set(afterFriday.keys) == [goneID, leavingID])
    }
}
