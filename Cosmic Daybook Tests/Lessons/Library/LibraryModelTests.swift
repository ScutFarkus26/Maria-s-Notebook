import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The library screen's model (plan "Library essentials", Step 5): the
/// sidebar's counts, a strand's numbered list, the open lesson's place and
/// ‹ › steps, the chips, and the saved choice of list.
@Suite("Library model")
@MainActor
struct LibraryModelTests {

    // MARK: - Fixture

    /// A Geometry album shaped like the Sample Class's: an Introduction strand
    /// of notes, a note filed under no strand, a strand opening with a note
    /// and two sections, a second strand, and a lesson merged away.
    private struct Album {
        let context: NSManagedObjectContext
        let howToUse: CDLesson
        let materials: CDLesson
        let readBefore: CDLesson
        let kinds: CDLesson
        let parts: CDLesson
        let measuring: CDLesson
        let angles: CDLesson
        let merged: CDLesson
        var all: [CDLesson] { [howToUse, materials, readBefore, kinds, parts, measuring, angles, merged] }
    }

    private func makeAlbum() throws -> Album {
        let context = try CoreDataTestHelpers.makeContext()
        func lesson(
            _ name: String, _ strand: String, order: Int64, section: String = "", note: Bool = false
        ) -> CDLesson {
            let lesson = CoreDataTestHelpers.seedLesson(in: context, name: name, area: "Geometry", sequence: strand)
            lesson.orderInSequence = order
            lesson.section = section
            lesson.isTeacherNote = note
            return lesson
        }
        let album = Album(
            context: context,
            howToUse: lesson("How to use this album", "Introduction", order: 0, note: true),
            materials: lesson("Materials list", "", order: 0, note: true),
            readBefore: lesson("Read before Lines", "Lines", order: 0, note: true),
            kinds: lesson("Kinds of lines", "Lines", order: 1, section: "Kinds"),
            parts: lesson("Parts of a line", "Lines", order: 2, section: "Kinds"),
            measuring: lesson("Measuring lines", "Lines", order: 3, section: "Measuring"),
            angles: lesson("Kinds of angles", "Angles", order: 0),
            merged: lesson("Kinds of line", LessonRetirement.strandName, order: 0)
        )
        let pages = CDLessonAttachment(context: context)
        pages.fileName = "Parts of a line — remade album pages.pdf"
        pages.fileType = "pdf"
        pages.attachedAt = Date()
        pages.scope = .lesson
        pages.lesson = album.parts
        #expect(CoreDataTestHelpers.save(context))
        return album
    }

    /// Three children, Ava who had Kinds of lines, Bea with a plan for
    /// Measuring lines, Cy whose Up next pick is Parts of a line.
    private func addClass(to album: Album, model: LibraryModel) throws {
        let context = album.context
        let ava = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava", lastName: "Stone", level: .upper)
        let bea = CoreDataTestHelpers.seedStudent(in: context, firstName: "Bea", lastName: "Kahn", level: .upper)
        let cyrus = CoreDataTestHelpers.seedStudent(in: context, firstName: "Cy", lastName: "Lane", level: .upper)
        let (avaID, beaID, cyID) = (try #require(ava.id), try #require(bea.id), try #require(cyrus.id))
        _ = PresentationFactory.makePresented(
            lessonID: try #require(album.kinds.id), studentIDs: [avaID], context: context
        )
        _ = PresentationFactory.makeDraft(
            lessonID: try #require(album.measuring.id), studentIDs: [beaID], context: context
        )
        #expect(CoreDataTestHelpers.save(context))
        model.roster = [avaID.uuidString: "Ava S", beaID.uuidString: "Bea K", cyID.uuidString: "Cy L"]
        model.nextByLesson = [
            try #require(album.parts.id).uuidString:
                .init(childIDs: [cyID.uuidString], day: Date(), isWholeClass: false)
        ]
    }

    // MARK: - Sidebar

    @Test("The sidebar counts every lesson and note but a merged one, and the album's notes open the album")
    func sidebarCounts() throws {
        let album = try makeAlbum()
        let areas = LibraryModel.outline(of: album.all)
        let geometry = try #require(areas.first { $0.name == "Geometry" })
        #expect(areas.count == 1)
        #expect(geometry.count == 7, "the merged lesson isn't counted")
        #expect(geometry.notesCount == 2, "the Introduction strand's note and the one filed under no strand")
        let strands = Dictionary(uniqueKeysWithValues: geometry.strands.map { ($0.name, $0.count) })
        #expect(strands == ["Lines": 4, "Angles": 1], "Introduction and unfiled hold notes only; Retired is hidden")
        #expect(LibraryModel.filing(ofArea: "Geometry", lessons: album.all.filter { !$0.isRetired }).areaNotes
            .map(\.name) == ["How to use this album", "Materials list"])
    }

    @Test("A strand spelled two ways is one row; an unfiled lesson (not a note) shows as Other")
    func sidebarTwinsAndUnfiled() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let lessons = [
            CoreDataTestHelpers.seedLesson(in: context, name: "Halves", area: "Math", sequence: "Fractions"),
            CoreDataTestHelpers.seedLesson(in: context, name: "Thirds", area: "Math", sequence: "fractions "),
            CoreDataTestHelpers.seedLesson(in: context, name: "Loose", area: "Math", sequence: "")
        ]
        #expect(CoreDataTestHelpers.save(context))
        let math = try #require(LibraryModel.outline(of: lessons).first)
        #expect(math.strands.count == 2)
        #expect(math.strands.first { !$0.name.isEmpty }?.count == 2)
        let unfiled = try #require(math.strands.first { $0.name.isEmpty })
        #expect(unfiled.count == 1 && unfiled.title == "Other")
        #expect(math.notesCount == 0)
    }

    // MARK: - A strand's list

    @Test("A strand's lessons are numbered 1… across its sections; its note is pinned on top with no number")
    func strandNumbering() throws {
        let album = try makeAlbum()
        let model = LibraryModel()
        try addClass(to: album, model: model)
        model.loadContent(for: .strand(area: "Geometry", name: "Lines"), lessons: album.all, in: album.context)
        let content = try #require(model.content)

        #expect(content.title == "Lines")
        #expect(content.notes.map(\.lesson.name) == ["Read before Lines"])
        #expect(content.notes.map(\.number) == [nil])
        #expect(content.bands.map(\.name) == ["Kinds", "Measuring"])
        #expect(content.bands.map { $0.rows.map(\.lesson.name) } == [
            ["Kinds of lines", "Parts of a line"], ["Measuring lines"]
        ])
        #expect(content.lessonRows.map(\.number) == [1, 2, 3])
        #expect(content.countLine == "3 lessons · 1 note for you")
    }

    @Test("A strand's rows carry who had each, who has it next, its pages and its plan, read without writing")
    func strandRowFacts() throws {
        let album = try makeAlbum()
        let model = LibraryModel()
        try addClass(to: album, model: model)
        model.loadContent(for: .strand(area: "Geometry", name: "Lines"), lessons: album.all, in: album.context)
        let content = try #require(model.content)
        let rows = Dictionary(uniqueKeysWithValues: content.lessonRows.map { ($0.lesson.name, $0) })
        #expect(rows["Kinds of lines"]?.hadCount == 1)
        #expect(rows["Parts of a line"]?.hasPages == true)
        #expect(rows["Parts of a line"]?.nextFor == ["Cy L"])
        #expect(rows["Measuring lines"]?.isPlanned == true)
        #expect(rows["Kinds of lines"]?.isPlanned == false)
        #expect(!album.context.hasChanges, "the library only reads")
    }

    @Test("Introduction and notes lists the album's notes and no lessons")
    func areaNotes() throws {
        let album = try makeAlbum()
        let model = LibraryModel()
        model.loadContent(for: .areaNotes(area: "Geometry"), lessons: album.all, in: album.context)
        let content = try #require(model.content)
        #expect(content.title == "Introduction and notes")
        #expect(content.notes.map(\.lesson.name) == ["How to use this album", "Materials list"])
        #expect(content.bands.isEmpty)
        #expect(content.countLine == "2 notes for you")
    }

    @Test("Up next and No pages yet have no strand list")
    func comingUpHasNoContent() throws {
        let album = try makeAlbum()
        let model = LibraryModel()
        model.loadContent(for: .strand(area: "Geometry", name: "Lines"), lessons: album.all, in: album.context)
        model.loadContent(for: .noPages, lessons: album.all, in: album.context)
        #expect(model.content == nil)
        #expect(model.source == .noPages)
    }

    // MARK: - Stepping

    @Test("A lesson's place, ‹ › neighbors and Read first follow the numbered list")
    func stepping() throws {
        let album = try makeAlbum()
        let model = LibraryModel()
        try addClass(to: album, model: model)

        let parts = try #require(model.standing(of: album.parts, lessons: album.all, in: album.context))
        #expect(parts.path == "Geometry › Lines")
        #expect(parts.place == "2 of 3")
        #expect(parts.previous == album.kinds)
        #expect(parts.next == album.measuring)
        #expect(parts.readFirst == [album.readBefore])
        #expect(parts.nextFor == ["Cy L"])
        #expect(parts.notYetCount == 2, "Ava and Bea: neither has had it, and it's next only for Cy")

        let first = try #require(model.standing(of: album.kinds, lessons: album.all, in: album.context))
        #expect(first.previous == nil && first.next == album.parts && first.place == "1 of 3")
        #expect(first.had.map(\.name) == ["Ava S"])
        #expect(first.notYetCount == 2)

        let last = try #require(model.standing(of: album.measuring, lessons: album.all, in: album.context))
        #expect(last.next == nil && last.previous == album.parts && last.place == "3 of 3")

        let note = try #require(model.standing(of: album.readBefore, lessons: album.all, in: album.context))
        #expect(note.place == nil && note.readFirst.isEmpty && note.notYetCount == 0 && note.nextFor.isEmpty)
    }

    // MARK: - Chips

    @Test("The filter narrows lessons, keeps section headings that still have rows, and leaves notes alone")
    func chips() throws {
        let album = try makeAlbum()
        let model = LibraryModel()
        try addClass(to: album, model: model)
        model.loadContent(for: .strand(area: "Geometry", name: "Lines"), lessons: album.all, in: album.context)
        let content = try #require(model.content)
        func names(_ chip: LibraryChip?) -> [[String]] {
            content.bands(keeping: chip).map { $0.rows.map(\.lesson.name) }
        }
        #expect(names(nil) == [["Kinds of lines", "Parts of a line"], ["Measuring lines"]])
        #expect(names(.given) == [["Kinds of lines"]])
        #expect(names(.notGiven) == [["Parts of a line"], ["Measuring lines"]])
        #expect(names(.noPages) == [["Kinds of lines"], ["Measuring lines"]])
        #expect(content.bands(keeping: .notGiven).last?.name == "Measuring")
        #expect(content.bands(keeping: .notGiven).first?.rows.first?.number == 2, "the filter keeps the strand's numbers")
        #expect(content.notes.count == 1)
    }

    @Test("No pages yet keeps Up next's lessons without pages; a chip narrows either list; the counts add up")
    func upNextLists() throws {
        let album = try makeAlbum()
        let model = LibraryModel()
        try addClass(to: album, model: model)
        model.loadContent(for: .strand(area: "Geometry", name: "Lines"), lessons: album.all, in: album.context)
        let rows = try #require(model.content?.lessonRows)
        let day = Date()
        model.upNext = [LibraryModel.UpNextGroup(subject: .geometry, entries: rows.map {
            LibraryModel.UpNextEntry(
                row: $0, subject: .geometry, strandName: "Lines", place: nil, day: day, isWhenReady: false
            )
        })]
        #expect(model.upNextCount == 3)
        #expect(model.noPagesCount == 2)
        func names(_ source: LibrarySource, _ chip: LibraryChip?) -> [String] {
            model.upNextGroups(for: source, chip: chip).flatMap(\.entries).map(\.row.lesson.name)
        }
        #expect(names(.upNext, nil) == ["Kinds of lines", "Parts of a line", "Measuring lines"])
        #expect(names(.noPages, nil) == ["Kinds of lines", "Measuring lines"])
        #expect(names(.upNext, .given) == ["Kinds of lines"])
        #expect(names(.noPages, .notGiven) == ["Measuring lines"])
        #expect(names(.upNext, .noPages) == ["Kinds of lines", "Measuring lines"])
    }

    @Test("Reading Up next writes nothing and takes the class's enrolled children only")
    func upNextReadsOnly() throws {
        let album = try makeAlbum()
        let context = album.context
        CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava", lastName: "Stone", level: .upper)
        CoreDataTestHelpers.seedStudent(
            in: context, firstName: "Gone", lastName: "Away", level: .upper, enrollmentStatus: .withdrawn
        )
        #expect(CoreDataTestHelpers.save(context))
        let model = LibraryModel()
        model.reloadUpNext(lessons: album.all, in: context, ledger: .inMemory(), writesPicks: true)
        #expect(Array(model.roster.values) == ["Ava S"])
        #expect(!context.hasChanges, "the library never writes Up next's picks")
    }

    // MARK: - The saved choice

    @Test("The chosen list saves as one string and reads back; a strand's empty name survives")
    func sourceStorage() {
        let sources: [LibrarySource] = [
            .upNext, .noPages, .areaNotes(area: "Geometry"),
            .strand(area: "Geometry", name: "Lines"), .strand(area: "Math", name: "")
        ]
        for source in sources {
            #expect(LibrarySource(storageValue: source.storageValue) == source)
        }
        #expect(LibrarySource(storageValue: "") == nil)
        #expect(LibrarySource(storageValue: "Geometry") == nil, "an old saved area opens on Up next")
    }
}
