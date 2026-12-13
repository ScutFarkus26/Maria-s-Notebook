import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Review fixes of 2026-12-13 on the Students pills and the import signal.
@Suite("Students roster review fixes")
@MainActor
struct StudentsRosterReviewFixTests {

    @Test("Arrow keys and Return follow the pills as drawn: by level, then name")
    func pillOrderFollowsLevels() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let ada = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada", level: .upper)
        let ben = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ben", level: .adolescent)
        let cy = CoreDataTestHelpers.seedStudent(in: context, firstName: "Cy", level: .upper)
        // Name order, as the snapshot hands them over.
        let order = StudentsView.pillOrder(of: [ada, ben, cy])
        #expect(order.map(\.objectID) == [ada, cy, ben].map(\.objectID))
        #expect(StudentsView.pillOrder(of: []).isEmpty)
    }

    @Test("A former student's pill says how she left")
    func formerTag() {
        #expect(RosterSignalText.formerTag(isTransferred: true) == .init(text: "Transferred", kind: .left))
        #expect(RosterSignalText.formerTag(isTransferred: false) == .init(text: "Withdrawn", kind: .left))
    }

    @Test("Meetings and day pads from iCloud or another copy reach the roster, queue and Coming up")
    func meetingImportsAreAnnounced() {
        let names = PersistentHistoryProcessor.presentationEntityNames
        #expect(["StudentMeeting", "ScheduledMeeting", "DayPad"].allSatisfy(names.contains))
        #expect(PersistentHistoryProcessor.entityNotices(for: ["ScheduledMeeting"]).presentation)
        #expect(!SidebarComingUp.watchedEntities.isDisjoint(with: names))
    }
}
