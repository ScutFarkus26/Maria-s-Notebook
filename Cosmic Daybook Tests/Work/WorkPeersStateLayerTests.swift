import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// State layer review 2026-11-22, item 14 on the work page: the Lesson Cohort
/// reads the lesson's work and the classmates' own work through predicates,
/// not the whole work table, and lists the same children with the same
/// "working on now".
@MainActor
@Suite("Work page peers fetch (state layer 14)")
struct WorkPeersStateLayerTests {

    @Test("The cohort, its tap targets and what a finished classmate is on now")
    func cohortFromNarrowFetches() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let ada = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada")
        let bea = CoreDataTestHelpers.seedStudent(in: context, firstName: "Bea")
        let cleo = CoreDataTestHelpers.seedStudent(in: context, firstName: "Cleo")
        let dot = CoreDataTestHelpers.seedStudent(in: context, firstName: "Dot")
        let ids = try [ada, bea, cleo, dot].map { try #require($0.id) }
        let chains = CoreDataTestHelpers.seedLesson(in: context, name: "Bead Chains")
        let squares = CoreDataTestHelpers.seedLesson(in: context, name: "Bead Squares")
        squares.orderInSequence = 1
        let chainsID = try #require(chains.id)
        let squaresID = try #require(squares.id)

        let mine = CoreDataTestHelpers.seedWorkModel(
            in: context, title: "Chains", studentID: ids[0], lessonID: chainsID
        )
        // Bea finished the chains and is on the squares now.
        let beasChains = CoreDataTestHelpers.seedWorkModel(
            in: context, title: "Chains", studentID: ids[1], lessonID: chainsID
        )
        beasChains.status = .mastered
        _ = CoreDataTestHelpers.seedWorkModel(in: context, title: "Squares", studentID: ids[1], lessonID: squaresID)
        // Cleo's row carries a status this build doesn't know: it reads as open.
        let cleosChains = CoreDataTestHelpers.seedWorkModel(
            in: context, title: "Chains", studentID: ids[2], lessonID: chainsID
        )
        cleosChains.statusRaw = "somethingNewer"
        // Dot has work on another lesson only.
        _ = CoreDataTestHelpers.seedWorkModel(in: context, title: "Squares", studentID: ids[3], lessonID: squaresID)
        #expect(CoreDataTestHelpers.save(context))

        let page = WorkDetailViewModel(workID: try #require(mine.id))
        page.loadWork(modelContext: context, saveCoordinator: SaveCoordinator())

        let cohort = page.lessonCohort.map { ($0.student.firstName, $0.status, $0.currentWorkTitle) }
        #expect(cohort.map(\.0) == ["Cleo", "Bea"])
        #expect(cohort.first?.1 == .active)
        #expect(cohort.first?.2 == nil)
        #expect(cohort.last?.1 == .mastered)
        #expect(cohort.last?.2 == "Bead Squares")
        #expect(page.peerWorkIDs[ids[1]] == beasChains.id)
        #expect(page.peerWorkIDs[ids[2]] == cleosChains.id)
        #expect(page.peerWorkIDs[ids[3]] == nil)
    }
}
