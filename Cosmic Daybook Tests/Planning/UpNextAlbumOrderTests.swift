import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Pick a strand lists a subject's strands in album order (Danny,
/// 2026-12-11; `UpNextLoader+AlbumOrder`): by each strand's earliest album
/// page, then the strands with no album page in the library's order.
@Suite("Up next album order", .serialized)
@MainActor
struct UpNextAlbumOrderTests {

    @Test("Pick a strand: strands by their earliest album page, then the unlinked ones in the library's order")
    func pickAStrandFollowsTheAlbum() throws {
        let context = try CoreDataTestHelpers.makeContext()
        var lessons: [String: CDLesson] = [:]
        for sequence in ["Algebra", "Decimals", "Fractions", "Numeration"] {
            let lesson = CoreDataTestHelpers.seedLesson(
                in: context, name: "\(sequence) 1", area: "Math", sequence: sequence
            )
            StrandService.assign(lesson)
            lessons[sequence] = lesson
        }
        lessons["Fractions"]?.albumLink = AlbumLink(albumID: "Math Part 2.pdf", pageIndex: 4, lessonTitle: nil)
        lessons["Algebra"]?.albumLink = AlbumLink(albumID: "Math Part 10.pdf", pageIndex: 1, lessonTitle: nil)
        lessons["Numeration"]?.albumLink = AlbumLink(albumID: "Math Part 2.pdf", pageIndex: 30, lessonTitle: nil)
        #expect(CoreDataTestHelpers.save(context))
        // The library's order (the strands' own places, so no key-value order is
        // written) decides only among strands with no album page: Decimals here.
        StrandService.applyOrder(["Numeration", "Decimals", "Fractions", "Algebra"], area: "Math", in: context)
        #expect(CoreDataTestHelpers.save(context))
        FilterOrderStore.resetCache()
        let child = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava", lastName: "Upper", level: .upper)
        #expect(CoreDataTestHelpers.save(context))
        let ava = try #require(child.id?.uuidString)

        let loaded = UpNextLoader(context: context, ledger: UpNextLedger.inMemory())
            .load(today: try CoreDataTestHelpers.day("2026-11-30"))
        let offered = loaded.input.strandOptions(child: ava, subject: .math).map(\.strand.sequence)

        #expect(offered == ["Fractions", "Numeration", "Algebra", "Decimals"], "Part 2 before Part 10, by page")
    }

    @Test("Pick a strand: with no album pages, strands follow the library's order, not their names")
    func pickAStrandFollowsTheLibraryOrder() throws {
        let context = try CoreDataTestHelpers.makeContext()
        for sequence in ["Algebra", "Fractions", "Numeration"] {
            StrandService.assign(
                CoreDataTestHelpers.seedLesson(in: context, name: "\(sequence) 1", area: "Math", sequence: sequence)
            )
        }
        #expect(CoreDataTestHelpers.save(context))
        StrandService.applyOrder(["Numeration", "Fractions", "Algebra"], area: "Math", in: context)
        #expect(CoreDataTestHelpers.save(context))
        FilterOrderStore.resetCache()
        let child = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava", lastName: "Upper", level: .upper)
        #expect(CoreDataTestHelpers.save(context))
        let ava = try #require(child.id?.uuidString)

        let loaded = UpNextLoader(context: context, ledger: UpNextLedger.inMemory())
            .load(today: try CoreDataTestHelpers.day("2026-11-30"))
        let offered = loaded.input.strandOptions(child: ava, subject: .math).map(\.strand.sequence)

        #expect(offered == ["Numeration", "Fractions", "Algebra"])
    }
}
