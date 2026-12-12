import CoreData
import Foundation
import SwiftUI
import Testing
@testable import CosmicDaybook

/// Pictures of the child's page (students essentials items 14 and 16): the
/// header over the Overview, drawn from the real views with `ImageRenderer`
/// for a class seeded here, wide (iPad and Mac) and on a phone, in both
/// appearances, with About folded and open. With `CHILD_PICTURES` set (pass
/// `TEST_RUNNER_CHILD_PICTURES=<folder>` to the run) each is saved there.
///
/// Not pictured: the tab picker, a segmented control `ImageRenderer` draws
/// blank, and the Add and Edit forms, which are scroll views.
@Suite("Student page pictures")
@MainActor
struct StudentPagePictureTests {

    private struct Seeded {
        let stack: CoreDataStack
        let ada: CDStudent
        let summary: StudentOverviewSummary
        let work: [CDWorkModel]
        let lessons: [UUID: CDLesson]
    }

    private struct Shot {
        let name: String
        let wide: Bool
        let about: Bool
        let width: CGFloat
    }

    private static var folder: URL? {
        ProcessInfo.processInfo.environment["CHILD_PICTURES"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    /// The school day `count` school days before today.
    private func schoolDaysBack(_ count: Int, in context: NSManagedObjectContext) -> Date {
        var day = AppCalendar.shared.startOfDay(for: Date())
        for _ in 0..<count {
            day = SchoolCalendarService.shared.previousSchoolDaySync(before: day, using: context)
        }
        return day
    }

    /// Ada Marsh, Upper Elementary in her second year, with the week the
    /// mockup shows: a math lesson with three classmates on the last school
    /// day, a flower lesson planned for today at 10:15, a report under way,
    /// a watch item, notes and this month's marks.
    private func seed() throws -> Seeded {
        let stack = try CoreDataTestHelpers.makeInMemoryStack()
        let context = stack.viewContext
        SchoolCalendarService.shared.invalidateCache()
        let calendar = AppCalendar.shared

        let ada = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada", lastName: "Marsh", level: .upper)
        ada.birthday = calendar.date(from: DateComponents(year: 2016, month: 3, day: 14))
        ada.nickname = ""
        ada.dateStarted = calendar.date(from: DateComponents(year: 2024, month: 8, day: 12))
        let classmates = [("Ben", "Ross"), ("Hana", "Kato"), ("Kai", "Lee")].map {
            CoreDataTestHelpers.seedStudent(in: context, firstName: $0.0, lastName: $0.1, level: .upper)
        }
        let adaID = try #require(ada.id)
        let adverbs = try seedLessons(for: ada, classmates: classmates, in: context)
        try seedHerWeek(adaID, reportLesson: try #require(adverbs.id), in: context)
        #expect(CoreDataTestHelpers.save(context))

        let model = StudentDetailViewModel(student: ada)
        model.loadData(viewContext: context, readsUpNext: false)
        let summary = StudentOverviewLoader.load(
            student: ada,
            plans: .init(
                upNext: model.upNext, openPlans: model.nextLessonsForStudent,
                plannedLessons: model.lessonsByID, readsUpNext: false
            ),
            in: context
        )
        let work = model.fetchWorkModelsForStudent(viewContext: context)
        return Seeded(
            stack: stack, ada: ada, summary: summary,
            work: work, lessons: model.lessonsForWork(work, viewContext: context)
        )
    }

    /// Her lessons given in five areas and the one planned for today at
    /// 10:15 with three classmates. Returns the language lesson her report
    /// belongs to.
    private func seedLessons(
        for ada: CDStudent, classmates: [CDStudent], in context: NSManagedObjectContext
    ) throws -> CDLesson {
        func lesson(_ name: String, _ area: String) -> CDLesson {
            CoreDataTestHelpers.seedLesson(in: context, name: name, area: area, sequence: name)
        }
        func give(_ lesson: CDLesson, to children: [CDStudent], schoolDaysAgo back: Int) {
            _ = PresentationFactory.makePresented(
                lesson: lesson, students: children, presentedAt: schoolDaysBack(back, in: context), context: context
            )
        }
        let adverbs = lesson("Adverbs", "Language")
        give(lesson("Fractions: adding unlike denominators", "Math"), to: [ada] + classmates, schoolDaysAgo: 1)
        give(lesson("Types of triangles", "Geometry"), to: [ada], schoolDaysAgo: 3)
        give(adverbs, to: [ada], schoolDaysAgo: 6)
        give(lesson("Timeline of life", "History"), to: [ada], schoolDaysAgo: 9)
        give(lesson("Parts of the root", "Botany"), to: [ada], schoolDaysAgo: 2)

        let today = AppCalendar.shared.startOfDay(for: Date())
        let tenFifteen = try #require(AppCalendar.shared.date(bySettingHour: 10, minute: 15, second: 0, of: today))
        _ = PresentationFactory.makeScheduled(
            lesson: lesson("Parts of the flower", "Biology"), students: [ada] + classmates,
            scheduledFor: tenFifteen, context: context
        )
        return adverbs
    }

    /// Her report, a watch item, her latest observation with a class note
    /// after it, and this week's marks.
    private func seedHerWeek(_ adaID: UUID, reportLesson: UUID, in context: NSManagedObjectContext) throws {
        let report = CoreDataTestHelpers.seedWorkModel(
            in: context, title: "Book report: Hatchet", studentID: adaID, lessonID: reportLesson
        )
        report.kind = .report
        let watch = CoreDataTestHelpers.seedNote(in: context, body: "Carrying in long multiplication")
        watch.scope = .student(adaID)
        watch.needsFollowUp = true
        watch.createdAt = schoolDaysBack(12, in: context)
        let observation = CoreDataTestHelpers.seedNote(
            in: context,
            body: "Ada worked through three unlike-denominator problems on her own and explained "
                + "her common denominator to Ben."
        )
        observation.scope = .student(adaID)
        observation.createdAt = schoolDaysBack(4, in: context)
        let classNote = CoreDataTestHelpers.seedNote(in: context, body: "The class planted bulbs.")
        classNote.scope = .all
        classNote.createdAt = schoolDaysBack(2, in: context)

        for back in 0...3 {
            let day = schoolDaysBack(back, in: context)
            let record = CoreDataTestHelpers.seedAttendance(in: context, studentID: adaID, date: day)
            record.status = back == 2 ? .tardy : .present
        }
    }

    /// Her next lesson drawn as today's Up next pick, so the picture shows
    /// Not ready (the pick itself lives in Today's ledger, not seeded here).
    private func asTodaysPick(_ summary: StudentOverviewSummary) -> StudentOverviewSummary {
        guard let next = summary.upNext else { return summary }
        var picked = summary
        picked.upNext = StudentOverviewSummary.UpNextLesson(
            lessonID: next.lessonID, lessonName: next.lessonName, subject: next.subject,
            day: next.day, time: next.time, groupSize: next.groupSize, isTodaysPick: true
        )
        return picked
    }

    private func page(_ seeded: Seeded, wide: Bool, aboutOpen: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            StudentPageHeader(
                student: seeded.ada, todayStatus: seeded.summary.todayStatus,
                onLogObservation: {}, onGiveLesson: {}, onPlanLesson: {}, onEdit: {}, onStartMeeting: {},
                onOpenDocuments: {}
            )
            StudentOverviewTab(
                student: seeded.ada,
                summary: asTodaysPick(seeded.summary),
                workCache: .constant(seeded.work),
                selectedWorkID: .constant(nil),
                lessonsByID: seeded.lessons,
                onWorkChanged: {},
                onNotReady: {},
                isAboutExpanded: aboutOpen
            )
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .environment(\.horizontalSizeClass, wide ? .regular : .compact)
        .previewEnvironment(using: seeded.stack)
    }

    @Test("The child's page: header and Overview, wide and on a phone")
    func pictures() throws {
        let seeded = try seed()
        // What the pictures should show, checked first.
        #expect(seeded.summary.lastLesson?.lessonName == "Fractions: adding unlike denominators")
        #expect(seeded.summary.lastLesson?.classmates == ["Ben R", "Hana K", "Kai L"])
        #expect(seeded.summary.upNext?.lessonName == "Parts of the flower")
        #expect(seeded.summary.upNext?.groupSize == 4)
        #expect(seeded.summary.areas.first { $0.area == "History" }?.isOverdue == true)
        #expect(seeded.summary.areas.first { $0.area == "Math" }?.isOverdue == false)
        #expect(seeded.summary.observation?.classNotesSince == 1)
        #expect(seeded.summary.todayStatus == .present)
        #expect(StudentPageHeader.detailLine(for: seeded.ada, todayStatus: .present)
            .hasSuffix("age 10 · Here today"))

        let shots = [
            Shot(name: "child-page-wide", wide: true, about: false, width: 1000),
            Shot(name: "child-page-wide-about", wide: true, about: true, width: 1000),
            Shot(name: "child-page-phone", wide: false, about: false, width: 390)
        ]
        for scheme in [ColorScheme.light, .dark] {
            for shot in shots {
                let view = page(seeded, wide: shot.wide, aboutOpen: shot.about)
                let png = try #require(LessonTimePictures.png(view, scheme: scheme, width: shot.width))
                #expect(png.count > 10_000)
                if let folder = Self.folder {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    let file = "\(shot.name)-\(scheme == .dark ? "dark" : "light").png"
                    try png.write(to: folder.appendingPathComponent(file))
                }
            }
        }
    }
}
