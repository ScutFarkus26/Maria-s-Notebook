import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// A child may follow three strands in a subject (Danny, 2026-12-11): Pick a
/// strand asks before the third instead of dropping the oldest, and all three
/// are kept and planned from.
@Suite("Up next three strands")
@MainActor
struct UpNextThreeStrandsTests {

    @Test("Three strands picked in a subject are all kept, and a next lesson in each is offered")
    func threeStrandsKept() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let sequences = ["Fractions", "Decimals", "Squaring"]
        for sequence in sequences {
            for number in 1...2 {
                let lesson = CoreDataTestHelpers.seedLesson(
                    in: context, name: "\(sequence) \(number)", area: "Math", sequence: sequence
                )
                lesson.orderInSequence = Int64(number)
                StrandService.assign(lesson)
            }
        }
        let child = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava", lastName: "Upper", level: .upper)
        #expect(CoreDataTestHelpers.save(context))
        let ava = try #require(child.id?.uuidString)
        let model = UpNextTodayModel()
        model.ledger = .inMemory()
        model.writesPicks = true
        model.refresh(context: context, now: try CoreDataTestHelpers.day("2026-11-30"))

        let strands = sequences.map { UpNextStrand(area: "Math", sequence: $0) }
        model.pickStrands(strands, subject: .math, for: [ava], context: context)

        #expect(model.currentStrands(child: ava, subject: .math) == strands)
        let input = try #require(model.loaded?.input)
        let offered = UpNextPlanner(input: input).offered(child: ava, subject: .math)
        // One lesson from each strand (one may be its second: today's pick took the first).
        #expect(Set(offered.compactMap { input.lessons[$0]?.strand }) == Set(strands))
        #expect(offered.count == 3)
    }
}
