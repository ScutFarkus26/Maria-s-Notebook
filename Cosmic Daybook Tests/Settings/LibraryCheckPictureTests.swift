import SwiftUI
import Testing
@testable import CosmicDaybook

/// Settings › Library check, drawn from the real results view with
/// `ImageRenderer`. With `LIBRARY_PICTURES` set (pass
/// `TEST_RUNNER_LIBRARY_PICTURES=<folder>`) the picture is saved there.
@Suite("Library check picture")
@MainActor
struct LibraryCheckPictureTests {

    private func item(
        _ name: String, _ area: String, _ sequence: String, order: Int = 0, album: String? = nil, page: Int = 0
    ) -> LibraryChecks.Item {
        LibraryChecks.Item(
            id: UUID(), name: name, area: area, sequence: sequence, order: order, albumID: album, albumPage: page
        )
    }

    @Test("The card draws with a few findings and with none")
    func draws() throws {
        let busy = LibraryChecks.run(lessons: [
            item("Area of a Circle", "Geometry", "Circle"), item("Area of a Circle", "Math", "Area"),
            item("Checker Board", "Math", "Multiplication"), item("Checkerboard", "Math", "Multiplication", order: 1),
            item("Unnamed in the album", "Geometry", "Measurment"), item("Perimeter", "Geometry", "Measurement"),
            item("First", "Math", "Counting", order: 0, album: "Math 1.pdf", page: 3),
            item("Second", "Math", "Counting", order: 1, album: "Math 1.pdf", page: 9),
            item("Third", "Math", "Counting", order: 2, album: "Math 1.pdf", page: 5)
        ], upcomingWithoutPages: [item("Perimeter", "Geometry", "Measurement")])
        let quiet = LibraryChecks.run(lessons: [])
        for (name, report) in [("Library check - findings", busy), ("Library check - clear", quiet)] {
            let card = SettingsGroup(.libraryCheck) {
                LibraryCheckResults(report: report)
            }
            let data = try #require(LessonTimePictures.png(card, scheme: .light, width: 402 - 32))
            #expect(!data.isEmpty)
            if let folder = ProcessInfo.processInfo.environment["LIBRARY_PICTURES"].map({ URL(fileURLWithPath: $0) }) {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try data.write(to: folder.appendingPathComponent("\(name).png"))
            }
        }
    }
}
