import CoreData
import SwiftUI
import Testing
@testable import CosmicDaybook

/// Pictures of the Jewish school add-on on the Sample Class (plan "Jewish
/// school add-on", checks): Settings › Add-ons, Today's This week card, the
/// This week sheet with its Kodesh section, a lesson's Through a Jewish lens
/// fold and the Parsha year map, drawn from their real views with `ImageRenderer` at the iPad's
/// landscape widths. The Sample Class is seeded the way the app seeds it,
/// from a small library, on Wednesday, December 17, 2025 (Miketz, in
/// Chanukah). `ImageRenderer` draws a `List` blank, so the sheet's sections
/// are stacked. With `JEWISH_SCHOOL_PICTURES` set (pass
/// `TEST_RUNNER_JEWISH_SCHOOL_PICTURES=<folder>`) the pictures are saved there.
@Suite("Jewish school add-on pictures")
@MainActor
struct JewishSchoolPictureTests {

    private struct SampleClass {
        let context: NSManagedObjectContext
        let today: Date
    }

    private func makeSampleClass() throws -> SampleClass {
        let source = try CoreDataTestHelpers.makeContext()
        let library: [(name: String, filing: [String])] = [
            ("Rivers and their work", ["Geography", "Work of Water"]),
            ("The water cycle", ["Geography", "Work of Water"]),
            ("Fundamental needs of people", ["History", "Fundamental Needs"]),
            ("Migration", ["History", "Fundamental Needs"]),
            ("Parts of a plant", ["Biology", "Botany"]),
            ("Color mixing", ["Art", "Color"]),
            ("The story of writing", ["Language", "History of Language"])
        ]
        for (index, entry) in library.enumerated() {
            let lesson = CoreDataTestHelpers.seedLesson(
                in: source, name: entry.name, area: entry.filing[0], sequence: entry.filing[1]
            )
            lesson.orderInSequence = Int64(index + 1)
            lesson.sortIndex = Int64(index + 1)
        }
        #expect(CoreDataTestHelpers.save(source))
        let sample = try CoreDataTestHelpers.makeContext()
        let today = try #require(
            HebrewParshaService.gregorian.date(from: DateComponents(year: 2025, month: 12, day: 17, hour: 9))
        )
        try SampleClassroomSeeder.prepare(lessonsFrom: source, sampleContext: sample, now: today)
        return SampleClass(context: sample, today: today)
    }

    @Test("Settings › Add-ons, the card, the sheet, a lesson's lens and the year map draw on the Sample Class")
    func draws() throws {
        let sample = try makeSampleClass()
        let links = ParshaConnectionService.allConnections(in: sample.context)
        #expect(links.count >= 4, "the Sample Class links a few lessons")
        let adapted = try #require(
            sample.context.object(CDLesson.self, id: SampleClassroomSeeder.sampleAdaptedLessonID)
        )
        #expect(AdaptedLessons.isAdapted(adapted))

        let week = JewishWeek(containing: sample.today)
        let model = ThisWeekModel.load(week: week, today: sample.today, in: sample.context)
        #expect(!model.linked.isEmpty)
        let map = ParshaYearMap.load(today: sample.today, in: sample.context)
        let around = map.rows.firstIndex(where: \.isThisWeek) ?? 0
        let rows = Array(map.rows[max(0, around - 3)..<min(map.rows.count, around + 6)])
        let lensLesson = try #require(AdaptedLessons.base(of: adapted))
        let kodesh = try #require(KodeshWeek.load(week: week, picked: nil, in: sample.context))

        for scheme in [ColorScheme.light, .dark] {
            try save(
                AddOnsSettingsView().padding(24), named: "1 Settings Add-ons", scheme: scheme, width: 700,
                context: sample.context
            )
            try save(
                ThisWeekCardContent(model: model, today: sample.today).padding(20),
                named: "2 Today This week card", scheme: scheme, width: 420, context: sample.context
            )
            try save(
                VStack(alignment: .leading, spacing: 18) {
                    ThisWeekSheetSections(
                        model: model, kodesh: kodesh, onPages: { _ in }, onPlan: { _ in }, onYearMap: {}
                    )
                }
                .padding(24),
                named: "3 This week sheet", scheme: scheme, width: 700, context: sample.context
            )
            try save(
                VStack(alignment: .leading, spacing: 12) { KodeshWeekSection(kodesh: kodesh) }.padding(24),
                named: "6 This week Kodesh", scheme: scheme, width: 700, context: sample.context
            )
            try save(
                LessonFold("Through a Jewish lens") { LessonJewishLensSection(lesson: lensLesson) }
                    .padding(24),
                named: "4 Lesson Jewish lens", scheme: scheme, width: 700, context: sample.context
            )
            try save(
                VStack(alignment: .leading, spacing: 12) {
                    ParshaYearMapGrid(map: ParshaYearMap(areas: map.areas, rows: rows))
                    ParshaYearMapKey()
                }
                .padding(24),
                named: "5 Parsha year map", scheme: scheme, width: 1366, context: sample.context
            )
        }
    }

    private func save(
        _ view: some View, named name: String, scheme: ColorScheme, width: CGFloat,
        context: NSManagedObjectContext
    ) throws {
        let framed = view
            .environment(\.managedObjectContext, context)
            .environment(SaveCoordinator())
            .environment(\.judaicAddOn, .allOn)
            .environment(\.isSampleClassroom, true)
        let data = LessonTimePictures.png(framed, scheme: scheme, width: width)
        #expect(data != nil, "\(name) drew nothing")
        guard let folder, let data else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: folder.appendingPathComponent("\(name)-\(scheme == .dark ? "dark" : "light").png"))
    }

    private var folder: URL? {
        ProcessInfo.processInfo.environment["JEWISH_SCHOOL_PICTURES"]
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
    }
}
