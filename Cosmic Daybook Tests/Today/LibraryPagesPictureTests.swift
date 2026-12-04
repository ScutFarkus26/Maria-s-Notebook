import Foundation
import SwiftUI
import Testing
@testable import CosmicDaybook

/// Pictures of Today's rows with their pages buttons (plan "Library
/// essentials", Step 1; mockup TodayRow): "Open pages" on a row whose lesson
/// has pages, "No pages yet" with "Album page" on one with only an album
/// link, and the strand place on compact rows. Drawn from the real row views
/// (`LessonTimePictures`) and saved when the run asks
/// (`TEST_RUNNER_LESSON_TIME_SHOT_DIR`). Sample names, not the class's.
@Suite("Library pages pictures")
@MainActor
struct LibraryPagesPictureTests {

    @Test("Pictures: Open pages and Album page on the open and compact rows, at iPhone and Mac widths")
    func rows() throws {
        for scheme in [ColorScheme.light, .dark] {
            for (name, width) in [("pages-rows-iphone", CGFloat(375)), ("pages-rows-mac", 640)] {
                // An iPhone is a compact width: compact rows show the icons alone.
                #if os(iOS)
                let list = Self.sampleList.environment(\.horizontalSizeClass, width < 500 ? .compact : .regular)
                #else
                let list = Self.sampleList
                #endif
                let png = try LessonTimePictures.save(list, named: name, scheme: scheme, width: width)
                #expect((png?.count ?? 0) > 1_000)
            }
        }
    }

    @Test("Picture: the album page panel's header and its state before the albums are open")
    func panel() throws {
        let page = AlbumPanelPage(albumID: "/Albums/Geometry.pdf", pageIndex: 41, lessonTitle: "Area of a Circle")
        let panel = AlbumPagePanel(page: page, onClose: {})
            .environment(AlbumLibrary(shelfDirectory: { nil }))
            .frame(height: 360)
        let png = try LessonTimePictures.save(panel, named: "album-panel", scheme: .light, width: 420)
        #expect((png?.count ?? 0) > 1_000)
    }

    private static var sampleList: some View {
        let maya = TodayOneListPictureTests.chip("Maya S"), theo = TodayOneListPictureTests.chip("Theo L")
        let lily = TodayOneListPictureTests.chip("Lily P"), ava = TodayOneListPictureTests.chip("Ava L")
        let menu = TodayOneListPictureTests.menu
        return VStack(alignment: .leading, spacing: 0) {
            LessonListRow(
                lessonName: "Decimal Fractions: Introduction",
                startTime: LessonClockTime(hour: 9, minute: 15),
                children: [maya, theo], hereText: "2 of 2 here", isPresented: false,
                trailingAccessorySystemName: "doc.richtext", trailingAccessoryLabel: "Open pages",
                onTrailingAccessoryTap: {}, form: .open,
                upNext: LessonRowUpNext(subject: .math, strandPosition: "Decimal Fractions · 4 of 23"),
                onGiven: {}, menuActions: menu
            )
            .todayNextHighlight(true)
            .padding(.vertical, 8)
            Divider()
            LessonListRow(
                lessonName: "The Nomenclature of Lines", children: [maya, lily], hereText: "2 of 2 here",
                isPresented: false, trailingAccessorySystemName: "doc.richtext",
                trailingAccessoryLabel: "Open pages", onTrailingAccessoryTap: {}, form: .compact,
                upNext: LessonRowUpNext(subject: .geometry, strandPosition: "Lines · 3 of 3"), menuActions: menu
            )
            .padding(.vertical, 8)
            Divider()
            LessonListRow(
                lessonName: "Function of Words: the Verb", children: [ava, theo], hereText: "2 of 2 here",
                isPresented: false, onOpenAlbumPage: {}, form: .compact,
                upNext: LessonRowUpNext(subject: .language, strandPosition: "Grammar · 6 of 12"), menuActions: menu
            )
            .padding(.vertical, 8)
            Divider()
            LessonListRow(
                lessonName: "Timeline of Life", children: [lily], hereText: "1 of 1 here", isPresented: false,
                onOpenAlbumPage: {}, form: .open,
                upNext: LessonRowUpNext(subject: .biology), onGiven: {}, menuActions: menu
            )
            .padding(.vertical, 8)
        }
        .padding(.horizontal, 20)
        .environment(\.lessonRowMenuDrawnAsLabel, true)
    }
}
