import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The year of her level's three-year cycle, from her birthday's Florida
/// grade (students essentials 2026-12-03, item 13): Upper is 4th–6th grade,
/// Adolescent 7th–9th, Lower 1st–3rd; outside the band or with no birthday
/// there is no year.
@Suite("Year in the cycle")
@MainActor
struct StudentCycleYearTests {

    /// December of the 2026–27 school year: ages count on September 1, 2026.
    private func reference() throws -> Date { try CoreDataTestHelpers.day("2026-12-03") }

    /// Born in March, so exactly `age` on September 1, 2026.
    private func born(age: Int) throws -> Date { try CoreDataTestHelpers.day("\(2026 - age)-03-01") }

    private func year(_ level: CDStudent.Level, age: Int) throws -> Int? {
        StudentCycleYear.year(level: level, birthday: try born(age: age), referenceDate: try reference())
    }

    @Test("Upper: 4th grade is the 1st year, 5th the 2nd, 6th the 3rd; outside the band, none")
    func upperBand() throws {
        #expect(try year(.upper, age: 9) == 1)
        #expect(try year(.upper, age: 10) == 2)
        #expect(try year(.upper, age: 11) == 3)
        #expect(try year(.upper, age: 8) == nil, "a 3rd grader moved up early")
        #expect(try year(.upper, age: 12) == nil, "a 7th grader still in Upper")
    }

    @Test("Adolescent: 7th, 8th and 9th grade, though the grade calculator calls 14 Graduated")
    func adolescentBand() throws {
        #expect(try year(.adolescent, age: 12) == 1)
        #expect(try year(.adolescent, age: 13) == 2)
        #expect(try year(.adolescent, age: 14) == 3)
        #expect(try year(.adolescent, age: 15) == nil)
        #expect(try year(.adolescent, age: 11) == nil)
    }

    @Test("Lower: 1st to 3rd grade; a kindergartner has no year")
    func lowerBand() throws {
        #expect(try year(.lower, age: 6) == 1)
        #expect(try year(.lower, age: 8) == 3)
        #expect(try year(.lower, age: 5) == nil)
    }

    @Test("The September 1 cutoff decides: born on it counts the year, born the day after doesn't")
    func cutoffEdge() throws {
        let ref = try reference()
        let onCutoff = try CoreDataTestHelpers.day("2016-09-01")
        let dayAfter = try CoreDataTestHelpers.day("2016-09-02")
        #expect(StudentCycleYear.year(level: .upper, birthday: onCutoff, referenceDate: ref) == 2)
        #expect(StudentCycleYear.year(level: .upper, birthday: dayAfter, referenceDate: ref) == 1)
    }

    @Test("No birthday: no year, and the labels show the level alone")
    func noBirthday() throws {
        #expect(StudentCycleYear.year(level: .upper, birthday: nil, referenceDate: try reference()) == nil)
        #expect(StudentCycleYear.shortLabel(level: .upper, year: nil) == "Upper")
        #expect(StudentCycleYear.longLabel(level: .upper, year: nil) == "Upper Elementary")
    }

    @Test("A child's short and long labels")
    func studentLabels() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let maya = CoreDataTestHelpers.seedStudent(in: context, firstName: "Maya", lastName: "Sela", level: .upper)
        maya.birthday = try born(age: 10)
        let ref = try reference()
        #expect(maya.cycleYear(on: ref) == 2)
        #expect(maya.cycleYearText(on: ref) == "2nd year")
        #expect(maya.levelAndYearShort(on: ref) == "Upper · 2nd year")
        #expect(maya.levelAndYearLong(on: ref) == "Upper Elementary · 2nd year")

        maya.birthday = nil
        #expect(maya.cycleYearText(on: ref) == nil)
        #expect(maya.levelAndYearShort(on: ref) == "Upper")
        #expect(StudentCycleYear.yearText(1) == "1st year")
        #expect(StudentCycleYear.yearText(3) == "3rd year")
    }
}
