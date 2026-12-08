import Foundation
import SwiftUI
import Testing
@testable import CosmicDaybook

/// Pictures of Today's one lesson list (docs/Plans/Plan - One lesson list on
/// Today.md), drawn from the real row views with `ImageRenderer`
/// (`LessonTimePictures`): the Next lesson open, the rest compact. Saved when
/// the run asks (`TEST_RUNNER_LESSON_TIME_SHOT_DIR`); the plan keeps them in
/// `docs/Pictures/One lesson list/`. Sample names, not the class's.
@Suite("Today one list pictures")
@MainActor
struct TodayOneListPictureTests {

    @Test("Pictures: the open Next row and compact rows, at iPhone and Mac widths")
    func rows() throws {
        for scheme in [ColorScheme.light, .dark] {
            for (name, width) in [("one-list-rows-iphone", CGFloat(375)), ("one-list-rows-mac", 640)] {
                let png = try LessonTimePictures.save(Self.sampleList, named: name, scheme: scheme, width: width)
                #expect((png?.count ?? 0) > 1_000)
            }
        }
    }

    @Test("A compact row draws the same with and without Up next's parts")
    func compactWithoutUpNext() {
        let plain = LessonListRow(
            lessonName: "Adolescent Math", children: [.init(id: UUID(), name: "Dina O")],
            hereText: "1 of 1 here", isPresented: false, form: .compact
        )
        #expect((LessonTimePictures.png(plain, scheme: .light, width: 375)?.count ?? 0) > 1_000)
    }

    @Test("Pictures: compact rows on the narrowest iPhone, with large text, and on iPad")
    func compactRowsNarrowAndLarge() throws {
        let cases: [(String, CGFloat, DynamicTypeSize)] = [
            ("compact-rows-se", 335, .large),
            ("compact-rows-narrow", 300, .large),
            ("compact-rows-large-text", 335, .accessibility2),
            ("compact-rows-xxxl", 362, .xxxLarge),
            ("compact-rows-ipad", 700, .large)
        ]
        for (name, width, size) in cases {
            let png = try LessonTimePictures.save(
                Self.compactList.environment(\.dynamicTypeSize, size), named: name, scheme: .light, width: width
            )
            #expect((png?.count ?? 0) > 1_000)
        }
    }

    /// Compact rows with long names, a time, a half and none: the rows that
    /// squeezed on a narrow iPhone ("Frac-tions 2", "Gi…").
    static var compactList: some View {
        let maya = chip("Maya S"), ora = chip("Ora K"), leah = chip("Leah B"), ava = chip("Ava R")
        return VStack(alignment: .leading, spacing: 0) {
            LessonListRow(
                lessonName: "The Article", startTime: LessonClockTime(hour: 10, minute: 0),
                children: [leah, ava], hereText: "2 of 2 here", isPresented: false,
                trailingAccessorySystemName: "doc.richtext", onTrailingAccessoryTap: {},
                form: .compact, upNext: LessonRowUpNext(subject: .language, strandPosition: "Grammar · 2 of 3"),
                onGiven: {}, menuActions: menu
            )
            .padding(.vertical, 8)
            Divider()
            LessonListRow(
                lessonName: "Fractions 2", children: [maya], hereText: "1 of 1 here", isPresented: false,
                trailingAccessorySystemName: "doc.richtext", onTrailingAccessoryTap: {},
                form: .compact, upNext: LessonRowUpNext(subject: .math, halfTag: "PM"),
                checkFirst: [maya.id: "Check first: Fractions 1 practice"], onGiven: {}, menuActions: menu
            )
            .padding(.vertical, 8)
            Divider()
            LessonListRow(
                lessonName: "Nomenclature of the Parts of a Straight Line",
                startTime: LessonClockTime(hour: 13, minute: 30),
                children: [ora, maya, chip("Noah K", absent: true)], hereText: "2 of 3 here", isPresented: false,
                trailingAccessorySystemName: "doc.richtext", onTrailingAccessoryTap: {},
                form: .compact, upNext: LessonRowUpNext(subject: .geometry, strandPosition: "Lines · 2 of 7"),
                onGiven: {}, menuActions: menu
            )
            .padding(.vertical, 8)
            Divider()
            LessonListRow(
                lessonName: "Timeline of Life", children: [chip("Zoe R")], isPresented: true,
                form: .compact, upNext: LessonRowUpNext(subject: .biology), menuActions: [menu[0]]
            )
            .padding(.vertical, 8)
        }
        .padding(.horizontal, 20)
        .environment(\.lessonRowMenuDrawnAsLabel, true)
    }

    static func chip(_ name: String, absent: Bool = false) -> TodayStudentChips.Chip {
        .init(id: UUID(), name: name, isAbsent: absent)
    }

    static let menu = [
        LessonRowAction(title: "Given…", systemImage: "checkmark.circle", action: {}),
        LessonRowAction(title: "Not ready…", systemImage: "hand.raised", action: {}),
        LessonRowAction(title: "Not today…", systemImage: "moon.zzz", action: {})
    ]

    /// The mockup's day, with sample names.
    static var sampleList: some View {
        let maya = chip("Maya S"), theo = chip("Theo L"), ora = chip("Ora K")
        let lily = chip("Lily P"), noah = chip("Noah K", absent: true), ava = chip("Ava L")
        return VStack(alignment: .leading, spacing: 0) {
            LessonListRow(
                lessonName: "The Nomenclature of Lines",
                startTime: LessonClockTime(hour: 9, minute: 15),
                children: [maya, theo, ora],
                hereText: "3 of 3 here",
                isPresented: false,
                trailingAccessorySystemName: "doc.richtext",
                onTrailingAccessoryTap: {},
                form: .open,
                upNext: LessonRowUpNext(
                    subject: .geometry, strandPosition: "Lines · 3 of 7", tags: ["Target"],
                    notes: ["Ora K has something else in the morning. Pick a time that works for her."]
                ),
                checkFirst: [maya.id: "Check first: Position of Two Lines practice",
                             ora.id: "Check first: Position of Two Lines practice"],
                onGiven: {},
                menuActions: menu
            )
            .todayNextHighlight(true)
            .padding(.vertical, 8)
            Divider()
            LessonListRow(
                lessonName: "Style", startTime: LessonClockTime(hour: 10, minute: 0),
                children: [maya, lily], hereText: "2 of 2 here", isPresented: false,
                trailingAccessorySystemName: "doc.richtext", onTrailingAccessoryTap: {},
                form: .compact, upNext: LessonRowUpNext(subject: .language), menuActions: menu
            )
            .padding(.vertical, 8)
            Divider()
            LessonListRow(
                lessonName: "Nomenclature of the Rhombus", startTime: LessonClockTime(hour: 11, minute: 0),
                children: [ava, theo], hereText: "2 of 2 here", isPresented: false,
                form: .compact, upNext: LessonRowUpNext(subject: .geometry),
                checkFirst: [ava.id: "Check first: Triangles practice"], menuActions: menu
            )
            .padding(.vertical, 8)
            Divider()
            LessonListRow(
                lessonName: "Addition", children: [lily, ava, noah], hereText: "2 of 3 here", isPresented: false,
                form: .compact, upNext: LessonRowUpNext(subject: .math, halfTag: "PM"), menuActions: menu
            )
            .padding(.vertical, 8)
            Divider()
            LessonListRow(
                lessonName: "Adolescent Math", startTime: LessonClockTime(hour: 14, minute: 0),
                children: [chip("Dina O")], hereText: "1 of 1 here", isPresented: false,
                form: .compact, menuActions: [menu[0]]
            )
            .padding(.vertical, 8)
            Divider()
            LessonListRow(
                lessonName: "Timeline of Life", children: [chip("Zoe R")], isPresented: true,
                form: .compact, upNext: LessonRowUpNext(subject: .biology), menuActions: [menu[0]]
            )
            .padding(.vertical, 8)
        }
        .padding(.horizontal, 20)
        .environment(\.lessonRowMenuDrawnAsLabel, true)
    }
}
