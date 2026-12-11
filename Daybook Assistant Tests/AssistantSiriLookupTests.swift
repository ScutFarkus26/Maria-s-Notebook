import Foundation
import CoreData
import Testing
@testable import Daybook_Assistant

// Daybook Assistant bug hunt 2026-10-20, Siri: sound-alike names on the grid
// and in Siri's answers (#26), and refusals that named a child in full on a
// locked phone (#29). The Restock findings (#28, #32) went with Restock.
@Suite("Assistant Siri: names and refusals")
@MainActor
struct AssistantSiriLookupTests {

    private let stack: CoreDataStack

    init() throws {
        stack = try AssistantTestSupport.makeStack()
    }

    private var context: NSManagedObjectContext { stack.viewContext }

    // MARK: - #26 Sound-alike names

    @Test("Sound-alike first names get an initial on the grid, as shared ones do")
    func soundAlikeGridNames() {
        let saraK = AssistantTestSupport.student("Sara", "Klein", in: context)
        let sarahA = AssistantTestSupport.student("Sarah", "Adler", in: context)
        let noa = AssistantTestSupport.student("Noa", "Levi", in: context)
        let noah = AssistantTestSupport.student("Noah", "Gold", in: context)
        let bet = AssistantTestSupport.student("Bet", "Ross", in: context)
        let beth = AssistantTestSupport.student("Beth", "Cole", in: context)
        // Sound-alike short forms too: the full name tells them apart.
        let rivka = AssistantTestSupport.student("Rivka", "Stone", in: context)
        let rivkah = AssistantTestSupport.student("Rivkah", "Shaw", in: context)

        let names = AttendanceGridNames.names(for: [saraK, sarahA, noa, noah, bet, beth, rivka, rivkah])

        #expect(names[saraK.objectID] == "Sara K")
        #expect(names[sarahA.objectID] == "Sarah A")
        #expect(names[noa.objectID] == "Noa L")
        #expect(names[noah.objectID] == "Noah G")
        #expect(names[bet.objectID] == "Bet")
        #expect(names[beth.objectID] == "Beth")
        #expect(names[rivka.objectID] == "Rivka Stone")
        #expect(names[rivkah.objectID] == "Rivkah Shaw")
    }

    // MARK: - #29 Refusals

    private func siri(on day: Date) -> SiriAttendance {
        SiriAttendance(stack: stack, role: .assistant, today: day.addingTimeInterval(9 * 3_600))
    }

    /// The error as written, case and name: `notStarted("Noa L")`.
    nonisolated private static func described(_ error: any Error) -> String {
        String(describing: error)
    }

    @Test("A child who has left is not found, by her grid name, never refused by her full name")
    func formerChildIsNotFound() throws {
        let day = try AssistantTestSupport.day("2031-01-07")
        let leah = AssistantTestSupport.student("Leah", "Hart", in: context)
        leah.enrollmentStatusRaw = CDStudent.EnrollmentStatus.withdrawn.rawValue
        leah.dateWithdrawn = day.addingTimeInterval(-7 * 86_400)
        AssistantTestSupport.student("Maya", "Stone", in: context)
        #expect(context.safeSave())

        let entity = try #require(StudentEntity(student: leah))
        #expect { try siri(on: day).student(for: entity) } throws: {
            Self.described($0) == #"studentNotFound("Leah")"#
        }
    }

    @Test("A child who hasn't started is refused by her grid name")
    func notStartedUsesGridName() throws {
        let day = try AssistantTestSupport.day("2031-01-07")
        let noa = AssistantTestSupport.student("Noa", "Levi", in: context)
        noa.dateStarted = day.addingTimeInterval(7 * 86_400)
        AssistantTestSupport.student("Noah", "Gold", in: context)
        #expect(context.safeSave())

        let entity = try #require(StudentEntity(student: noa))
        #expect { try siri(on: day).student(for: entity) } throws: {
            Self.described($0) == #"notStarted("Noa L")"#
        }
    }
}
