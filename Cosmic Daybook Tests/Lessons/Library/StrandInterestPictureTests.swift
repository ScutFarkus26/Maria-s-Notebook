import SwiftUI
import Testing
@testable import CosmicDaybook

/// The open strands board (plan "Library essentials", Step 6; mockup board
/// 4), drawn from its real card views with `ImageRenderer`: the Mac's middle
/// column and the iPad in portrait, light and dark. With `LIBRARY_PICTURES`
/// set (pass `TEST_RUNNER_LIBRARY_PICTURES=<folder>`) the pictures are saved
/// there.
@Suite("Open strands pictures")
@MainActor
struct StrandInterestPictureTests {

    private func lesson(
        _ id: String, _ name: String, story: Bool = false, needs: [String] = [], file: String? = nil
    ) -> StrandInterest.Lesson {
        StrandInterest.Lesson(
            id: id, name: name, isStory: story, prerequisiteIDs: needs,
            pages: file.map { StrandInterest.Pages(attachmentID: $0, fileName: $0) }
        )
    }

    /// Board 4's Biology, with its sample names.
    private var board: StrandInterest.Board {
        let names = ["Noa", "Shira", "Eli", "Micah", "Ari", "Lena", "Tova", "Dov", "Maya", "Yoni", "Sam", "Dina"]
        let roster = Dictionary(uniqueKeysWithValues: names.map { ($0, $0) })
        let heard: Set<String> = ["Noa", "Shira", "Eli", "Micah", "Ari", "Lena", "Tova"]
        let family = (1...20).map { lesson("F\($0)", "Family \($0)", file: "Family \(($0 - 1) / 4).pdf") }
        let input = StrandInterest.Input(
            area: "Biology",
            strands: [
                .init(name: "Great Stories", lessons: [
                    lesson("S1", "The Story of the Coming of Life", story: true),
                    lesson("S2", "The Great River", story: true)
                ]),
                .init(name: "Botany: The Leaf", lessons: [
                    lesson("L1", "Parts of the Leaf", needs: ["S1"]), lesson("L2", "The Main Function of the Leaf"),
                    lesson("L3", "Leaf Shapes"), lesson("L4", "Leaf Margins")
                ]),
                .init(name: "Botany: The Root", lessons: [
                    lesson("R1", "Parts of the Root", needs: ["S1"]), lesson("R2", "Kinds of Roots")
                ]),
                .init(name: "Zoology: Animal Story Material", lessons: [
                    lesson("Z1", "The Story of the Animals", needs: ["S1"]), lesson("Z2", "Body Coverings")
                ]),
                .init(name: "Ecology", lessons: [
                    lesson("E1", "Chart of Interdependence"), lesson("E2", "Food Chains")
                ]),
                .init(name: "Scientific Classification", lessons: family)
            ],
            roster: roster,
            had: ["S1": heard, "L1": heard, "Z1": heard],
            asked: [
                "L2": ["Noa", "Shira", "Eli"], "R1": ["Micah"],
                "Z2": ["Ari", "Lena", "Tova", "Dov", "Maya"], "E2": ["Yoni"]
            ]
        )
        return StrandInterest.board(input)
    }

    private func page(width: CGFloat) -> some View {
        StrandInterestBoard(board: board, width: width) { StrandInterestCard(card: $0) }
            .frame(width: width)
            .background(AppTheme.Colors.paneBackground)
    }

    @Test("The open strands board draws in light and dark, at the Mac's column width and the iPad's in portrait")
    func draws() throws {
        let board = board
        #expect(board.cards.count == 5)
        #expect(board.cards.first { $0.strand == "Scientific Classification" }?.countLine
            == "20 lessons → about 5 steps")
        for scheme in [ColorScheme.light, .dark] {
            #expect(try save(page(width: 390), named: "Open strands Mac column", scheme: scheme, width: 390) != nil)
            try save(page(width: 560), named: "Open strands Mac column wide", scheme: scheme, width: 560)
            try save(page(width: 820), named: "Open strands iPad portrait", scheme: scheme, width: 820)
        }
    }

    @discardableResult
    private func save(_ view: some View, named name: String, scheme: ColorScheme, width: CGFloat) throws -> Data? {
        let data = LessonTimePictures.png(view, scheme: scheme, width: width)
        if let folder, let data {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: folder.appendingPathComponent("\(name)-\(scheme == .dark ? "dark" : "light").png"))
        }
        return data
    }

    private var folder: URL? {
        ProcessInfo.processInfo.environment["LIBRARY_PICTURES"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }
}
