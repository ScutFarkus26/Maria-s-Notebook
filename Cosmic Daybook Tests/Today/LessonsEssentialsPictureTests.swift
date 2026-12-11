import CoreData
import Foundation
import SwiftUI
import Testing
@testable import CosmicDaybook

/// Pictures for plan "Lessons essentials": the sweep line and Next up on
/// Today, and the weekly look's cells and lists, drawn from the real views
/// with `ImageRenderer` (`LessonTimePictures`). Saved when the run asks
/// (`TEST_RUNNER_LESSON_TIME_SHOT_DIR`); the plan keeps them in
/// `docs/Pictures/Lessons essentials/`. Sample names, not the class's.
/// The Given and sweep sheets are forms, which `ImageRenderer` draws blank.
@Suite("Lessons essentials pictures")
@MainActor
struct LessonsEssentialsPictureTests {

    @Test("Pictures: the sweep line and Next up under Today's lessons")
    func sweepAndNextUp() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let rows = [("Checkerboard", "Math", 3, 9), ("Parts of Speech", "Language", 1, 4), ("Rays", "Geometry", 2, 1)]
            .map { name, subject, count, waited in
                NextUpList.Row(
                    objectID: CDLessonAssignment(context: context).objectID, lessonID: UUID().uuidString,
                    lessonName: name, subject: subject, childCount: count, waitedDays: waited
                )
            }
        let view = VStack(alignment: .leading, spacing: 16) {
            // The sweep line is a Needs you row since plan "Today in two halves".
            TodayNeedsYouRow(row: TodayNeedsYou.rows(TodayNeedsYou.Input(unansweredEarlier: 3))[0]) { _ in }
            TodayNextUpList(rows: rows, onAdd: { _ in })
        }
        .padding()
        for scheme in [ColorScheme.light, .dark] {
            let png = try LessonTimePictures.save(view, named: "sweep-line-and-next-up", scheme: scheme, width: 375)
            #expect((png?.count ?? 0) > 1_000)
        }
    }

    @Test("Pictures: the weekly look's Days since cells and practice lists")
    func weeklyLook() throws {
        let context = try CoreDataTestHelpers.makeContext()
        func item(_ child: String, _ title: String, weeks: Int, movedOn: String? = nil) -> UpNextWeeklyLook.Practice {
            var practice = UpNextWeeklyLook.Practice(
                workObjectID: CDWorkModel(context: context).objectID, childName: child, title: title, weeks: weeks
            )
            practice.movedOnTo = movedOn
            return practice
        }
        let lists = UpNextWeeklyLook.PracticeLists(
            old: [item("Maya S", "Bead frame practice", weeks: 5), item("Theo L", "Sentence analysis", weeks: 3)],
            masteredQuestions: [item("Ora K", "Lines nomenclature", weeks: 1, movedOn: "Rays")]
        )
        let view = VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 6) {
                UpNextDaysSinceCell(days: 0, window: 20)
                UpNextDaysSinceCell(days: 6, window: 20)
                UpNextDaysSinceCell(days: 12, window: 20)
                UpNextDaysSinceCell(days: nil, window: 20)
            }
            UpNextWeeklyPracticeLists(lists: lists, onAnswer: { _, _ in })
        }
        .padding()
        for scheme in [ColorScheme.light, .dark] {
            let png = try LessonTimePictures.save(view, named: "weekly-look", scheme: scheme, width: 640)
            #expect((png?.count ?? 0) > 1_000)
        }
    }
}
