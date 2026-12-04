import CoreData
import Foundation
import SwiftUI
import Testing
@testable import CosmicDaybook

/// Pictures of the Learning tab (students essentials item 17), drawn from the
/// real views with `ImageRenderer` for a class seeded here: wide with This
/// year and All 3 years, and on a phone, in both appearances. With
/// `LEARNING_PICTURES` set (pass `TEST_RUNNER_LEARNING_PICTURES=<folder>` to
/// the run) each is saved there.
///
/// Not pictured: the scroll view around the content. The segmented This
/// year / All 3 years control is drawn, but `ImageRenderer` draws it as a
/// yellow placeholder.
@Suite("Learning tab pictures")
@MainActor
struct StudentLearningPictureTests {

    private struct Seeded {
        let stack: CoreDataStack
        let summary: StudentLearningSummary
    }

    private struct Shot {
        let name: String
        let wide: Bool
        let scope: LearningScope
        let width: CGFloat
    }

    private static var folder: URL? {
        ProcessInfo.processInfo.environment["LEARNING_PICTURES"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    /// The school day `count` school days before today.
    private func schoolDaysBack(_ count: Int, in context: NSManagedObjectContext) -> Date {
        var day = AppCalendar.shared.startOfDay(for: Date())
        for _ in 0..<count {
            day = SchoolCalendarService.shared.previousSchoolDaySync(before: day, using: context)
        }
        return AppCalendar.shared.date(byAdding: .hour, value: 10, to: day) ?? day
    }

    /// A day of last school year (the year starts Aug 1 here).
    private func lastYear(month: Int, day: Int) -> Date {
        let calendar = AppCalendar.shared
        let today = Date()
        let year = SchoolYear.containing(today, startMonth: 8, startDay: 1, calendar: calendar).beginYear
        let begin = month >= 8 ? year - 1 : year
        return calendar.date(from: DateComponents(year: begin, month: month, day: day, hour: 10)) ?? today
    }

    private struct Strand {
        let area: String
        let sequence: String
        let names: [String]
    }

    private let strands = [
        Strand(area: "Math", sequence: "Fractions", names: [
            "Fraction insets", "Naming fractions", "Notation", "Comparing fractions", "Fractions of a set",
            "Adding like denominators", "Equivalence", "Adding unlike denominators", "Subtracting fractions"
        ]),
        Strand(area: "Math", sequence: "Multiplication", names: [
            "Bead frame", "Checkerboard", "Long multiplication", "Flat bead frame", "Multiplying decimals"
        ]),
        Strand(area: "Geometry", sequence: "Triangles", names: [
            "Types of triangles", "Parts of a triangle", "Congruence", "Similarity", "Equivalence of triangles"
        ]),
        Strand(area: "Geometry", sequence: "Solids", names: ["Geometric solids", "Nets", "Volume"]),
        Strand(area: "Language", sequence: "Grammar symbols", names: ["Noun", "Article", "Adjective", "Verb"]),
        Strand(area: "Language", sequence: "Adverbs", names: ["Adverbs", "Adverb grammar box"]),
        Strand(area: "History", sequence: "Timeline of life", names: ["Clock of eras", "Timeline of life"])
    ]

    /// Ada Marsh with the mockup's strands: Fractions four mastered, two
    /// practicing, Equivalence her Up next pick; Long multiplication being
    /// watched; Triangles nine school days since its last lesson; Grammar
    /// symbols finished last year; Solids not started.
    private func seed() throws -> Seeded {
        let stack = try CoreDataTestHelpers.makeInMemoryStack()
        let context = stack.viewContext
        SchoolCalendarService.shared.invalidateCache()
        let ada = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada", lastName: "Marsh", level: .upper)
        let classmates = [("Ben", "Ross"), ("Hana", "Kato"), ("Kai", "Lee")].map {
            CoreDataTestHelpers.seedStudent(in: context, firstName: $0.0, lastName: $0.1, level: .upper)
        }
        let adaID = try #require(ada.id)
        var lessons: [String: CDLesson] = [:]
        for strand in strands {
            for (index, name) in strand.names.enumerated() {
                let lesson = CoreDataTestHelpers.seedLesson(
                    in: context, name: name, area: strand.area, sequence: strand.sequence
                )
                lesson.orderInSequence = Int64(index)
                lessons[name] = lesson
            }
        }
        try seedHerLessons(ada, classmates: classmates, lessons: lessons, in: context)
        #expect(CoreDataTestHelpers.save(context))

        let summary = StudentLearningLoader.load(
            studentID: adaID, upNextLessonID: lessons["Equivalence"]?.id, in: context, startMonth: 8, startDay: 1
        )
        return Seeded(stack: stack, summary: summary)
    }

    /// Her lessons: given, mastered or practicing, and her open work.
    private func seedHerLessons(
        _ ada: CDStudent, classmates: [CDStudent], lessons: [String: CDLesson], in context: NSManagedObjectContext
    ) throws {
        let adaID = try #require(ada.id)
        func give(_ name: String, on date: Date, group: Bool = false, proficient: Bool = false) throws {
            let lesson = try #require(lessons[name])
            let given = PresentationFactory.makePresented(
                lesson: lesson, students: group ? [ada] + classmates : [ada], presentedAt: date, context: context
            )
            let row = CDLessonPresentation(context: context)
            row.studentID = adaID.uuidString
            row.lessonID = try #require(lesson.id).uuidString
            row.presentationID = given.id?.uuidString
            row.state = proficient ? .proficient : .presented
            row.presentedAt = date
            if proficient { row.masteredAt = date }
            if name == "Long multiplication" { row.followUpActionRaw = PresentationFollowUpAction.watchWork.rawValue }
        }
        let fractions = strands[0].names
        for (index, name) in fractions.prefix(6).enumerated() {
            try give(name, on: schoolDaysBack(36 - index * 7, in: context), group: index == 5, proficient: index < 4)
        }
        try give("Bead frame", on: lastYear(month: 3, day: 10), proficient: true)
        try give("Checkerboard", on: lastYear(month: 4, day: 21), proficient: true)
        try give("Long multiplication", on: schoolDaysBack(3, in: context))
        try give("Types of triangles", on: schoolDaysBack(20, in: context), proficient: true)
        try give("Parts of a triangle", on: schoolDaysBack(9, in: context))
        for (index, name) in strands[4].names.enumerated() {
            try give(name, on: lastYear(month: 2, day: 2 + index * 7), proficient: true)
        }
        try give("Adverbs", on: schoolDaysBack(2, in: context), group: true)
        try give("Timeline of life", on: schoolDaysBack(4, in: context))
        let work = CoreDataTestHelpers.seedWorkModel(
            in: context, title: "Long multiplication", studentID: adaID,
            lessonID: try #require(lessons["Long multiplication"]?.id)
        )
        work.status = .active
    }

    private func tab(_ seeded: Seeded, shot: Shot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            StudentLearningControls(scope: .constant(shot.scope), onOpenYearPlan: {})
            Divider()
            StudentLearningContent(summary: seeded.summary, scope: shot.scope, isWide: shot.wide)
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
        }
        .environment(\.horizontalSizeClass, shot.wide ? .regular : .compact)
        .previewEnvironment(using: seeded.stack)
    }

    /// What the pictures should show, checked before they are drawn.
    private func checkWhatThePicturesShow(_ summary: StudentLearningSummary) {
        var lines: [String: String] = [:]
        var labels: [String: String] = [:]
        for strand in summary.strands {
            lines[strand.sequence] = strand.line
            labels[strand.sequence] = strand.accessibilityLabel
        }
        let expectedLines: [String: String] = [
            "Fractions": "Next: Equivalence · in the line",
            "Multiplication": "Practicing Long multiplication · watching",
            "Triangles": "Next: Congruence · 9 school days since last",
            "Solids": "Not started",
            "Grammar symbols": "All 4 mastered",
            "Adverbs": "Next: Adverb grammar box",
            "Timeline of life": "Next: Clock of eras"
        ]
        #expect(lines == expectedLines)
        let fractionsLabel = "Fractions, Math: 4 of 9 mastered, 2 practicing. Next: Equivalence, in the line."
        #expect(labels["Fractions"] == fractionsLabel)
        let thisYear: [String] = summary.strands(in: .thisYear).map(\.sequence).sorted()
        let expectedThisYear: [String] = ["Adverbs", "Fractions", "Multiplication", "Timeline of life", "Triangles"]
        #expect(thisYear == expectedThisYear)
        #expect(summary.strands(in: .allYears).count == strands.count)
        let latest: [String] = summary.given(in: .thisYear).prefix(1).map { "\($0.name), \($0.groupSize)" }
        #expect(latest == ["Adding like denominators, 4"])
    }

    @Test("The Learning tab: This year and All 3 years wide, This year on a phone")
    func pictures() throws {
        let seeded = try seed()
        checkWhatThePicturesShow(seeded.summary)

        let shots = [
            Shot(name: "learning-wide-this-year", wide: true, scope: .thisYear, width: 1000),
            Shot(name: "learning-wide-all-years", wide: true, scope: .allYears, width: 1000),
            Shot(name: "learning-phone-this-year", wide: false, scope: .thisYear, width: 390)
        ]
        for scheme in [ColorScheme.light, .dark] {
            for shot in shots {
                let view = tab(seeded, shot: shot)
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
