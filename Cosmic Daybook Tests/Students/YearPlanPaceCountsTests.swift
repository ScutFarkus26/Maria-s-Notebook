import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// State layer review 2026-11-22, item 15: the year plan's pace summary is
/// counted once per load, not on every draw, and gives the numbers the old
/// per-draw formulas gave.
@MainActor
@Suite("Year plan pace counts at load (state layer 15)", .serialized)
struct YearPlanPaceCountsTests {

    private let cal = AppCalendar.shared

    private func seedEntry(
        in context: NSManagedObjectContext, student: CDStudent, lesson: CDLesson, daysFromToday: Int, order: Int64
    ) -> CDYearPlanEntry {
        let entry = CDYearPlanEntry(context: context)
        entry.studentID = student.id?.uuidString ?? ""
        entry.lessonID = lesson.id?.uuidString ?? ""
        entry.plannedDate = cal.date(byAdding: .day, value: daysFromToday, to: AppCalendar.startOfDay(Date()))
        entry.sequenceGroupKey = "Geometry::Polygons"
        entry.orderInSequence = order
        entry.statusRaw = YearPlanEntryStatus.planned.rawValue
        return entry
    }

    @Test("The counts match the per-draw formulas, and hold still until the next load")
    func countedAtLoad() throws {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        SchoolCalendarService.shared.invalidateCache()
        let student = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada")
        let lessons = (0..<3).map {
            CoreDataTestHelpers.seedLesson(in: context, name: "Polygon \($0)", area: "Geometry", sequence: "Polygons")
        }
        let past = seedEntry(in: context, student: student, lesson: lessons[0], daysFromToday: -2, order: 0)
        _ = seedEntry(in: context, student: student, lesson: lessons[1], daysFromToday: 5, order: 1)
        _ = seedEntry(in: context, student: student, lesson: lessons[2], daysFromToday: 6, order: 2)
        #expect(CoreDataTestHelpers.save(context))

        let model = StudentYearPlanViewModel()
        model.load(studentID: student.id, context: context)

        // The formulas the tab used to run on every draw.
        let ahead = model.entries.filter { ($0.isPlanned || $0.isPromoted) && !$0.isSatisfied(by: model.satisfaction) }
        let behind = model.entries.filter {
            $0.isBehindPace(satisfiedBy: model.satisfaction, schoolYearStart: model.yearStart)
        }.count
        let carried = model.entries.filter {
            $0.isCarriedOver(yearStart: model.yearStart) && !$0.isSatisfied(by: model.satisfaction)
        }.count
        let days = ahead.compactMap(\.plannedDate).sorted()
        let gaps = zip(days, days.dropFirst()).map { cal.dateComponents([.day], from: $0, to: $1).day ?? 0 }

        #expect(model.openEntryCount == ahead.count)
        #expect(model.openEntryCount == 3)
        #expect(model.behindPaceCount == behind)
        #expect(model.carriedOverCount == carried)
        #expect(behind + carried == 1)
        #expect(model.compressedCount == gaps.filter { $0 < 2 }.count)
        #expect(model.averageSpacingDays == Double(gaps.reduce(0, +)) / Double(gaps.count))

        // Skipped without a reload: the numbers are the load's.
        past.statusRaw = YearPlanEntryStatus.skipped.rawValue
        #expect(model.openEntryCount == 3)
        #expect(model.behindPaceCount + model.carriedOverCount == 1)

        // The next load counts again.
        model.load(studentID: student.id, context: context)
        #expect(model.openEntryCount == 2)
        #expect(model.behindPaceCount == 0)
        #expect(model.carriedOverCount == 0)
        #expect(model.compressedCount == 1)
        #expect(model.averageSpacingDays == 1)
    }
}
