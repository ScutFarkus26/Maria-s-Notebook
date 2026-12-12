import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The student page speed fixes (docs/Plans/Plan - Student page speed.md):
/// the Meetings tab reads only this child's work and lessons, and Not ready
/// on the Up next card doesn't run the class's line again after the change.
@Suite("Student page speed")
@MainActor
struct StudentPageSpeedTests {

    // MARK: - Meetings tab

    @Test("The Meetings tab reads her work and lessons, never a classmate's")
    func meetingsSnapshotIsHers() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let ada = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada", lastName: "Marsh")
        let adaID = try #require(ada.id)
        let ben = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ben", lastName: "Ross")
        let benID = try #require(ben.id)

        let fractions = CoreDataTestHelpers.seedLesson(in: context, name: "Fractions")
        let adasWork = CoreDataTestHelpers.seedWorkModel(
            in: context, title: "Fractions practice", studentID: adaID, lessonID: try #require(fractions.id)
        )
        adasWork.id = UUID()
        _ = PresentationFactory.makePresented(lesson: fractions, students: [ada], context: context)
        // Ben's own work and lessons, each on a lesson of its own.
        for index in 0..<12 {
            let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Ben's \(index)")
            let work = CoreDataTestHelpers.seedWorkModel(
                in: context, title: "Ben's work \(index)", studentID: benID, lessonID: try #require(lesson.id)
            )
            work.id = UUID()
            _ = PresentationFactory.makePresented(lesson: lesson, students: [ben], context: context)
        }
        #expect(CoreDataTestHelpers.save(context))
        let adasWorkID = try #require(adasWork.id)
        context.reset()

        let snapshot = MeetingWorkSnapshotHelper.snapshot(
            for: adaID, lastMeetingDate: nil, workOverdueDays: 14, in: context
        )

        #expect(snapshot.stats.open.compactMap(\.id) == [adasWorkID])
        #expect(snapshot.ownedRows.compactMap(\.id) == [adasWorkID])
        #expect(snapshot.lessonsSince.count == 1)
        let work = context.registeredObjects.compactMap { $0 as? CDWorkModel }
        #expect(work.count == 1)
        #expect(work.allSatisfy { $0.studentID == adaID.uuidString })
        let presentations = context.registeredObjects.compactMap { $0 as? CDLessonAssignment }
        #expect(presentations.count == 1)
        #expect(presentations.allSatisfy { $0.resolvedStudentIDs == [adaID] })
    }

    @Test("A row she shares with a classmate still counts as hers")
    func meetingsSnapshotKeepsSharedWork() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let ada = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada", lastName: "Marsh")
        let adaID = try #require(ada.id)
        let ben = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ben", lastName: "Ross")
        let benID = try #require(ben.id)
        let shared = CoreDataTestHelpers.seedWorkModel(in: context, title: "Project", studentID: benID)
        shared.id = UUID()
        shared.isSharedRow = true
        for id in [adaID, benID] {
            let participant = CDWorkParticipantEntity(context: context)
            participant.id = UUID()
            participant.studentID = id.uuidString
            participant.work = shared
        }
        #expect(CoreDataTestHelpers.save(context))

        let snapshot = MeetingWorkSnapshotHelper.snapshot(
            for: adaID, lastMeetingDate: nil, workOverdueDays: 14, in: context
        )
        #expect(snapshot.stats.open.count == 1)
        #expect(snapshot.ownedRows.isEmpty)
    }

    // MARK: - Not ready

    @Test("Not ready from the student page doesn't run the line again after the change")
    func notReadyWithoutRefresh() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let fractions = (1...3).map { number in
            let lesson = CoreDataTestHelpers.seedLesson(
                in: context, name: "Fractions \(number)", area: "Math", sequence: "Fractions"
            )
            lesson.orderInSequence = Int64(number)
            return lesson
        }
        let children = ["Ava", "Bea", "Cai"].map {
            CoreDataTestHelpers.seedStudent(in: context, firstName: $0, lastName: "Upper", level: .upper)
        }
        _ = PresentationFactory.makePresented(
            lesson: fractions[0], students: children,
            presentedAt: try CoreDataTestHelpers.day("2026-11-02"), context: context
        )
        #expect(CoreDataTestHelpers.save(context))
        let line = UpNextTodayModel()
        line.ledger = .inMemory()
        line.writesPicks = true
        line.refresh(context: context, now: try CoreDataTestHelpers.day("2026-11-30"))
        let card = try #require(line.cards.first)
        let plan = try #require(line.plan(for: card, in: context))
        let ava = try #require(children[0].id?.uuidString)

        try line.takeOff([ava], from: card, notReady: true, context: context, refreshes: false)

        // The change is saved (her first not-ready day: the group waits a day with her)...
        #expect(plan.studentIDs.contains(ava))
        #expect(plan.scheduledFor.map { $0 > (try? CoreDataTestHelpers.day("2026-11-30")) ?? .distantFuture } == true)
        #expect(line.ledger.notReady(for: ava)[card.pick.lessonID]?.count == 1)
        #expect(!context.hasChanges)
        // ...and the line still shows what it read before: it wasn't run again.
        let after = try #require(line.cards.first)
        #expect(after.children.contains { $0.id == ava })
    }
}
