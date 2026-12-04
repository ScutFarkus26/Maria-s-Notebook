import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// One spelling for each level, and "Promoted <date>" read from the level
/// history (students essentials 2026-12-03, item 9).
@Suite("Level names and promotion lines")
@MainActor
struct LevelNamesTests {

    @Test("Each level has one long and one short name, and the report's levels use them")
    func oneSpellingPerLevel() {
        #expect(CDStudent.Level.allCases.map(\.title) == ["Lower Elementary", "Upper Elementary", "Adolescent"])
        #expect(CDStudent.Level.allCases.map(\.shortTitle) == ["Lower", "Upper", "Adolescent"])
        for level in AttendanceEmailLevel.allCases {
            let student = CDStudent.Level(rawValue: level.rawValue)
            #expect(student != nil)
            #expect(level.title == student?.title)
            #expect(level.shortTitle == student?.shortTitle)
        }
    }

    @Test("The history lists every step oldest first, and the latest reads as Promoted with its day")
    func historyFromLevelChanges() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let maya = CoreDataTestHelpers.seedStudent(in: context, firstName: "Maya", lastName: "Sela", level: .lower)
        #expect(CoreDataTestHelpers.save(context))
        let first = try CoreDataTestHelpers.day("2025-08-25")
        let second = try CoreDataTestHelpers.day("2026-08-24")

        StudentLevelHistory.change(maya, to: .upper, on: first)
        StudentLevelHistory.change(maya, to: .adolescent, on: second)
        #expect(CoreDataTestHelpers.save(context))

        let history = StudentLevelHistory.history(of: maya)
        #expect(history.map(\.to) == [.upper, .adolescent])
        #expect(history.map(\.on) == [first, second])
        let latest = try #require(StudentLevelHistory.latestStep(of: maya))
        #expect(latest.isPromotion)
        #expect(latest.title == "Promoted")
        #expect(latest.summary == "Promoted \(DateFormatters.mediumDate.string(from: second))")
        #expect(latest.detail == "Upper → Adolescent on \(DateFormatters.mediumDate.string(from: second))")
    }

    @Test("The history comes from the level changes, not the student's own two fields")
    func rowsWinOverLegacyFields() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let maya = CoreDataTestHelpers.seedStudent(in: context, firstName: "Maya", lastName: "Sela", level: .lower)
        #expect(CoreDataTestHelpers.save(context))
        let day = try CoreDataTestHelpers.day("2026-08-24")
        StudentLevelHistory.change(maya, to: .upper, on: day)
        // Fields an older build wrote differently: the rows still decide.
        maya.previousLevel = .adolescent
        maya.dateLastPromoted = try CoreDataTestHelpers.day("2020-01-01")
        #expect(CoreDataTestHelpers.save(context))

        let latest = try #require(StudentLevelHistory.latestStep(of: maya))
        #expect(latest.from == .lower)
        #expect(latest.on == day)
    }

    @Test("A child whose only change came before the level history still shows it, and a step down isn't a promotion")
    func legacyStepAndStepDown() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let ora = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ora", lastName: "Fine", level: .lower)
        ora.previousLevel = .upper
        let day = try CoreDataTestHelpers.day("2025-09-02")
        ora.dateLastPromoted = day
        let leo = CoreDataTestHelpers.seedStudent(in: context, firstName: "Leo", lastName: "Hart", level: .upper)
        #expect(CoreDataTestHelpers.save(context))

        let step = try #require(StudentLevelHistory.latestStep(of: ora))
        #expect(StudentLevelHistory.history(of: ora).count == 1)
        #expect(!step.isPromotion)
        #expect(step.title == "Level Changed")
        #expect(step.summary == "Moved to Lower \(DateFormatters.mediumDate.string(from: day))")
        #expect(StudentLevelHistory.history(of: leo).isEmpty)
        #expect(StudentLevelHistory.latestStep(of: leo) == nil)
    }
}
