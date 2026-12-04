import CoreData
import SwiftUI
import Testing
@testable import CosmicDaybook

/// The library screen (plan "Library essentials", Step 5; mockup boards 1
/// and 7), drawn from its real row and header views with `ImageRenderer`
/// over a small in-memory class: the Mac's three panes one at a time, and
/// the iPad in portrait, in light and dark. `ImageRenderer` draws a `List`
/// blank, so each pane is its rows stacked as the list stacks them. With
/// `LIBRARY_PICTURES` set (pass `TEST_RUNNER_LIBRARY_PICTURES=<folder>`)
/// the pictures are saved there.
@Suite("Library screen pictures")
@MainActor
struct LibraryPictureTests {

    // MARK: - A small class

    private struct Library {
        let context: NSManagedObjectContext
        let model: LibraryModel
        let lessons: [CDLesson]
        let open: CDLesson
        let note: CDLesson
    }

    private func makeLibrary() throws -> Library {
        let context = try CoreDataTestHelpers.makeContext()
        var lessons: [CDLesson] = []
        func lesson(
            _ name: String, _ area: String, _ strand: String, _ order: Int64, section: String = "", note: Bool = false
        ) -> CDLesson {
            let lesson = CoreDataTestHelpers.seedLesson(in: context, name: name, area: area, sequence: strand)
            lesson.orderInSequence = order
            lesson.section = section
            lesson.isTeacherNote = note
            lessons.append(lesson)
            return lesson
        }
        _ = lesson("How to use the Geometry album", "Geometry", "Introduction", 0, note: true)
        let note = lesson("Read before Lines", "Geometry", "Lines", 0, note: true)
        _ = lesson("Kinds of lines", "Geometry", "Lines", 1, section: "Kinds")
        let open = lesson("Parts of a straight line", "Geometry", "Lines", 2, section: "Kinds")
        _ = lesson("Positions of a straight line", "Geometry", "Lines", 3, section: "Kinds")
        _ = lesson("Measuring a line segment", "Geometry", "Lines", 4, section: "Measuring")
        _ = lesson("Kinds of angles", "Geometry", "Angles", 0)
        _ = lesson("Parts of an angle", "Geometry", "Angles", 1)
        _ = lesson("Triangles by sides", "Geometry", "Triangles", 0)
        _ = lesson("Golden bead addition", "Math", "Golden beads", 0)
        _ = lesson("Stamp game addition", "Math", "Stamp game", 0)
        _ = lesson("Parts of speech: the noun", "Language", "Grammar", 0)
        addPages(to: lessons, in: context)
        let model = try classOf(lessons: lessons, open: open, in: context)
        model.reloadOutline(from: lessons)
        model.loadContent(for: .strand(area: "Geometry", name: "Lines"), lessons: lessons, in: context)
        return Library(context: context, model: model, lessons: lessons, open: open, note: note)
    }

    private func addPages(to lessons: [CDLesson], in context: NSManagedObjectContext) {
        for withPages in lessons where ["Kinds of lines", "Measuring a line segment", "Golden bead addition"]
            .contains(withPages.name) {
            let pages = CDLessonAttachment(context: context)
            pages.fileName = "\(withPages.name) — remade album pages.pdf"
            pages.fileType = "pdf"
            pages.attachedAt = Date()
            pages.scope = .lesson
            pages.lesson = withPages
        }
    }

    /// Ten children: six have had Kinds of lines, two the open lesson (whose
    /// pages aren't made yet: the empty state; a PDF view doesn't draw here), and
    /// Up next has three picks this week.
    private func classOf(
        lessons: [CDLesson], open: CDLesson, in context: NSManagedObjectContext
    ) throws -> LibraryModel {
        let names = ["Maya", "Eli", "Noa", "Ben", "Lior", "Tamar", "Ari", "Dina", "Yael", "Sam"]
        let children = names.map {
            CoreDataTestHelpers.seedStudent(in: context, firstName: $0, lastName: "Stone", level: .upper)
        }
        let ids = children.compactMap(\.id)
        _ = PresentationFactory.makePresented(
            lessonID: try #require(lessons[2].id), studentIDs: Array(ids.prefix(6)), context: context
        )
        _ = PresentationFactory.makePresented(
            lessonID: try #require(open.id), studentIDs: Array(ids.prefix(2)), context: context
        )
        #expect(CoreDataTestHelpers.save(context))

        let model = LibraryModel()
        model.roster = Dictionary(uniqueKeysWithValues: zip(ids.map(\.uuidString), names.map { "\($0) S" }))
        let thursday = Calendar.current.nextDate(
            after: Date(), matching: DateComponents(weekday: 5), matchingPolicy: .nextTime
        ) ?? Date()
        model.nextByLesson = [
            try #require(open.id).uuidString: .init(
                childIDs: ids[6...8].map(\.uuidString), day: thursday, isWholeClass: false
            ),
            try #require(lessons[6].id).uuidString: .init(
                childIDs: ids[2...3].map(\.uuidString), day: Date(), isWholeClass: false
            ),
            try #require(lessons[9].id).uuidString: .init(
                childIDs: ids[4...6].map(\.uuidString), day: thursday, isWholeClass: false
            )
        ]
        return model
    }

    // MARK: - Panes

    private func sidebar(_ model: LibraryModel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            LibraryListHeading(title: "Coming up")
            LibrarySidebarRow(title: "Up next", count: "\(model.upNextCount)", systemImage: "sparkles")
            LibrarySidebarRow(
                title: "No pages yet", count: LibrarySidebarView.noPagesCount(model),
                systemImage: "doc.badge.ellipsis", countTint: .orange
            )
            LibraryListHeading(title: "Albums").padding(.top, 8)
            ForEach(model.areas) { area in
                HStack(spacing: 6) {
                    Image(systemName: area.name == "Geometry" ? "chevron.down" : "chevron.right")
                        .font(AppTheme.ScaledFont.caption)
                        .foregroundStyle(.secondary)
                    LibrarySidebarRow(title: area.name, count: "\(area.count)", isArea: true)
                }
                if area.name == "Geometry" {
                    Group {
                        if area.notesCount > 0 { LibrarySidebarRow.notes(count: area.notesCount) }
                        ForEach(area.strands) { strand in
                            LibrarySidebarRow(title: strand.title, count: "\(strand.count)")
                                .padding(6)
                                .background(
                                    strand.name == "Lines" ? Color.accentColor.opacity(0.18) : .clear,
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                        }
                    }
                    .padding(.leading, 18)
                }
            }
        }
        .padding(14)
    }

    private func strandList(_ model: LibraryModel, selected: CDLesson?) -> some View {
        let content = model.content
        return VStack(alignment: .leading, spacing: 0) {
            LibraryListTitle(
                title: content?.title ?? "",
                subtitle: ["Geometry", content?.countLine].compactMap(\.self).joined(separator: " · ")
            )
            .padding(.horizontal, 14)
            .padding(.top, 12)
            LessonsFilterChipBar(chip: .constant(nil)).chips.padding(.horizontal, 14).padding(.vertical, 8)
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                if let notes = content?.notes, !notes.isEmpty {
                    LibraryListHeading(title: "Read first · not part of any record", isNotes: true)
                    ForEach(notes) { row in
                        LibraryLessonRow(row: row)
                            .padding(6)
                            .background(Color.brown.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
                ForEach(content?.bands ?? []) { band in
                    if !band.name.isEmpty { LibraryListHeading(title: band.name).padding(.top, 6) }
                    ForEach(band.rows) { row in
                        LibraryLessonRow(row: row)
                            .padding(6)
                            .background(
                                row.lesson == selected ? Color.accentColor.opacity(0.18) : .clear,
                                in: RoundedRectangle(cornerRadius: 6)
                            )
                    }
                }
            }
            .padding(14)
        }
    }

    private func upNextList(_ model: LibraryModel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            LibraryListTitle(title: "Up next", subtitle: "What the rotation will ask for this week, by subject")
                .padding(.horizontal, 14)
                .padding(.top, 12)
            LessonsFilterChipBar(chip: .constant(nil)).chips.padding(.horizontal, 14).padding(.vertical, 8)
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                ForEach(model.upNextGroups(for: .upNext, chip: nil)) { group in
                    LibraryListHeading(title: group.subject.title).padding(.top, 6)
                    ForEach(group.entries) { LibraryUpNextRow(entry: $0) }
                }
            }
            .padding(14)
        }
    }

    private func lessonPane(_ lesson: CDLesson, standing: LibraryModel.Standing?) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.medium) {
            LessonPageHeader(lesson: lesson, standing: standing, onOpen: { _ in }, onGive: { _ in })
            LessonPagesView(lesson: lesson, remade: .none)
                .frame(height: 360)
        }
        .padding(20)
    }

    /// Up next as the model would read it: the three picks, by subject.
    private func fillUpNext(_ library: Library) {
        let model = library.model
        model.loadContent(for: .strand(area: "Geometry", name: "Lines"), lessons: library.lessons, in: library.context)
        let geometryRows = model.content?.lessonRows ?? []
        model.loadContent(for: .strand(area: "Geometry", name: "Angles"), lessons: library.lessons, in: library.context)
        let angleRows = model.content?.lessonRows ?? []
        model.loadContent(
            for: .strand(area: "Math", name: "Golden beads"), lessons: library.lessons, in: library.context
        )
        let mathRows = model.content?.lessonRows ?? []
        func entry(
            _ row: LibraryModel.Row, _ subject: UpNextSubject, _ strand: String, _ place: String
        ) -> LibraryModel.UpNextEntry {
            let day = row.lessonID.flatMap { model.nextByLesson[$0.uuidString]?.day } ?? Date()
            return .init(row: row, subject: subject, strandName: strand, place: place, day: day, isWhenReady: false)
        }
        model.upNext = [
            .init(subject: .math, entries: mathRows.map { entry($0, .math, "Golden beads", "1/1") }),
            .init(subject: .geometry, entries: [
                entry(angleRows[0], .geometry, "Angles", "1/2"),
                entry(geometryRows[1], .geometry, "Lines", "2/4")
            ])
        ]
        model.loadContent(for: .strand(area: "Geometry", name: "Lines"), lessons: library.lessons, in: library.context)
    }

    // MARK: - Pictures

    @Test("The library's panes draw in light and dark, at the Mac's widths and the iPad's in portrait")
    func draws() throws {
        let library = try makeLibrary()
        fillUpNext(library)
        let model = library.model
        let standing = model.standing(of: library.open, lessons: library.lessons, in: library.context)
        let noteStanding = model.standing(of: library.note, lessons: library.lessons, in: library.context)
        #expect(standing?.place == "2 of 4")

        for scheme in [ColorScheme.light, .dark] {
            // The Mac: each pane at its width in the three-pane window.
            #expect(try LessonTimePictures.save(
                sidebar(model), named: "Library Mac 1 sidebar", scheme: scheme, width: 250, in: folder
            ) != nil)
            try LessonTimePictures.save(
                strandList(model, selected: library.open), named: "Library Mac 2 strand", scheme: scheme,
                width: 390, in: folder
            )
            try LessonTimePictures.save(
                upNextList(model), named: "Library Mac 2 up next", scheme: scheme, width: 390, in: folder
            )
            try LessonTimePictures.save(
                lessonPane(library.open, standing: standing), named: "Library Mac 3 lesson", scheme: scheme,
                width: 640, in: folder
            )
            try LessonTimePictures.save(
                lessonPane(library.note, standing: noteStanding), named: "Library Mac 3 note", scheme: scheme,
                width: 640, in: folder
            )
            // The iPad in portrait: the list, then the lesson full screen.
            try LessonTimePictures.save(
                strandList(model, selected: library.open), named: "Library iPad portrait 1 list", scheme: scheme,
                width: 820, in: folder
            )
            try LessonTimePictures.save(
                lessonPane(library.open, standing: standing), named: "Library iPad portrait 2 lesson",
                scheme: scheme, width: 820, in: folder
            )
        }
    }

    private var folder: URL? {
        ProcessInfo.processInfo.environment["LIBRARY_PICTURES"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }
}

private extension LessonTimePictures {
    /// Draws `view` and saves it to `folder` as `<name>-<scheme>.png` when a folder is given.
    @discardableResult
    static func save(
        _ view: some View, named name: String, scheme: ColorScheme, width: CGFloat, in folder: URL?
    ) throws -> Data? {
        let data = png(view, scheme: scheme, width: width)
        if let folder, let data {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: folder.appendingPathComponent("\(name)-\(scheme == .dark ? "dark" : "light").png"))
        }
        return data
    }
}
