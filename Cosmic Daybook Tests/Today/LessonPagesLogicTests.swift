import Foundation
import Testing
@testable import CosmicDaybook

/// A lesson's pages from Today (plan "Lesson pages beside Today"): where Open
/// pages goes, which lesson Next lesson moves to, what the side panel shows,
/// and the header's words. The views themselves aren't driven here.
@Suite("Lesson pages beside Today")
@MainActor
struct LessonPagesLogicTests {

    // MARK: - Route

    @Test("A PDF goes in the panel where there's room, else the teaching view")
    func pdfRoute() {
        #expect(LessonPagesRoute.decide(isPDF: true, isCompactWidth: false) == .panel)
        #expect(LessonPagesRoute.decide(isPDF: true, isCompactWidth: true) == .teaching)
    }

    @Test("Pages that aren't a PDF open the old way at every width")
    func otherFilesRoute() {
        #expect(LessonPagesRoute.decide(isPDF: false, isCompactWidth: false) == .openOutside)
        #expect(LessonPagesRoute.decide(isPDF: false, isCompactWidth: true) == .openOutside)
    }

    // MARK: - Next lesson

    private let first = UUID(), second = UUID(), third = UUID(), fourth = UUID()

    @Test("Next lesson is the next one after this not yet recorded")
    func nextSkipsRecorded() {
        let order = [
            LessonPagesStop(id: first, isRecorded: false),
            LessonPagesStop(id: second, isRecorded: true),
            LessonPagesStop(id: third, isRecorded: false),
            LessonPagesStop(id: fourth, isRecorded: false)
        ]
        #expect(LessonPagesNext.next(after: first, in: order) == third)
        #expect(LessonPagesNext.next(after: third, in: order) == fourth)
    }

    @Test("Nothing left after this one: no Next lesson, and no wrap round")
    func nextAtTheEnd() {
        let order = [
            LessonPagesStop(id: first, isRecorded: false),
            LessonPagesStop(id: second, isRecorded: false),
            LessonPagesStop(id: third, isRecorded: true)
        ]
        #expect(LessonPagesNext.next(after: second, in: order) == nil)
        #expect(LessonPagesNext.next(after: third, in: order) == nil)
    }

    @Test("A recorded lesson still moves on to the next one")
    func nextFromRecorded() {
        let order = [
            LessonPagesStop(id: first, isRecorded: true),
            LessonPagesStop(id: second, isRecorded: false)
        ]
        #expect(LessonPagesNext.next(after: first, in: order) == second)
    }

    @Test("A lesson that left today moves to the first one not yet recorded")
    func nextFromGone() {
        let order = [
            LessonPagesStop(id: first, isRecorded: true),
            LessonPagesStop(id: second, isRecorded: false)
        ]
        #expect(LessonPagesNext.next(after: UUID(), in: order) == second)
        #expect(LessonPagesNext.next(after: UUID(), in: []) == nil)
    }

    @Test("After Given, Next lesson keeps its place in the order remembered")
    func nextAfterGiven() {
        // The teaching view came to `second` with four lessons on the list;
        // Given moved `second` to Done Today, and `first` was skipped.
        let remembered = [first, second, third, fourth]
        let now = [
            LessonPagesStop(id: first, isRecorded: false),
            LessonPagesStop(id: third, isRecorded: false),
            LessonPagesStop(id: fourth, isRecorded: false)
        ]
        let order = LessonPagesNext.stops(remembered: remembered, now: now)
        #expect(order.map(\.id) == remembered)
        #expect(order[1].isRecorded)
        #expect(LessonPagesNext.next(after: second, in: order) == third)
        // Without the remembered order it would go back to the skipped one.
        #expect(LessonPagesNext.next(after: second, in: now) == first)
    }

    @Test("A lesson added since comes after the remembered ones")
    func stopsAddNewLessons() {
        let added = UUID()
        let order = LessonPagesNext.stops(
            remembered: [first, second],
            now: [LessonPagesStop(id: second, isRecorded: false), LessonPagesStop(id: added, isRecorded: false)]
        )
        #expect(order.map(\.id) == [first, second, added])
        #expect(order[0].isRecorded)
        #expect(LessonPagesNext.stops(remembered: [], now: []).isEmpty)
    }

    // MARK: - The side panel

    @Test("Closing the teaching view: open pages follow the lesson it ended on")
    func panelAfterTeaching() {
        #expect(TodayPanel.afterTeaching(.lessonPages(presentationID: first), endedOn: third)
            == .lessonPages(presentationID: third))
        #expect(TodayPanel.afterTeaching(.albumPage(page), endedOn: third) == .albumPage(page))
        #expect(TodayPanel.afterTeaching(nil, endedOn: third) == nil)
    }

    private let page = AlbumPanelPage(albumID: "Geometry.pdf", pageIndex: 147, lessonTitle: "Area of a Circle")

    @Test("An open to-do comes first; the pages wait under it")
    func todoFirst() {
        let panel = TodayPanel.lessonPages(presentationID: first)
        #expect(TodayPanel.shown(todoOpen: true, panel: panel) == .todo)
        #expect(TodayPanel.shown(todoOpen: false, panel: panel) == .lessonPages(presentationID: first))
        #expect(TodayPanel.shown(todoOpen: true, panel: nil) == .todo)
        #expect(TodayPanel.shown(todoOpen: false, panel: nil) == nil)
    }

    @Test("Pages or an album page take the Mac's right column; a to-do or no panel keeps it")
    func macRightColumn() {
        let pages = TodayPanel.lessonPages(presentationID: first)
        #expect(!TodayPanel.showsMacRightColumn(todoOpen: false, panel: pages))
        #expect(!TodayPanel.showsMacRightColumn(todoOpen: false, panel: .albumPage(page)))
        #expect(TodayPanel.showsMacRightColumn(todoOpen: false, panel: nil))
        #expect(TodayPanel.showsMacRightColumn(todoOpen: true, panel: nil))
    }

    @Test("A to-do over open pages brings the right column back until it closes")
    func macRightColumnTodoOverPages() {
        let pages = TodayPanel.lessonPages(presentationID: first)
        #expect(TodayPanel.showsMacRightColumn(todoOpen: true, panel: pages))
        #expect(TodayPanel.showsMacRightColumn(todoOpen: true, panel: .albumPage(page)))
        #expect(!TodayPanel.showsMacRightColumn(todoOpen: false, panel: pages))
    }

    @Test("One panel: pages replace an album page, another row's pages replace the first")
    func panelSwitches() {
        var panel: TodayPanel? = .albumPage(page)
        #expect(panel?.lessonPagesID == nil)
        #expect(TodayPanel.shown(todoOpen: false, panel: panel) == .albumPage(page))

        panel = .lessonPages(presentationID: first)
        #expect(panel?.lessonPagesID == first)

        panel = .lessonPages(presentationID: second)
        #expect(panel?.lessonPagesID == second)
        #expect(TodayPanel.shown(todoOpen: false, panel: panel) == .lessonPages(presentationID: second))

        panel = .albumPage(page)
        #expect(panel?.lessonPagesID == nil)
    }

    // MARK: - Words

    @Test("Remade pages are called that; other pages by their title")
    func subtitle() {
        #expect(LessonPagesText.subtitle(fileTitle: "Area of a Circle — remade album pages", page: 1, of: 3)
            == "Remade album pages · page 1 of 3")
        #expect(LessonPagesText.subtitle(fileTitle: "Circle notes", page: 2, of: 2)
            == "Circle notes · page 2 of 2")
        #expect(LessonPagesText.subtitle(fileTitle: "Circle notes", page: 1, of: nil) == "Circle notes")
        #expect(LessonPagesText.subtitle(fileTitle: "  ", page: 1, of: 4) == "Page 1 of 4")
    }

    @Test("The page place stays within the file")
    func pagePlace() {
        #expect(LessonPagesText.pagePlace(page: 5, of: 3) == "page 3 of 3")
        #expect(LessonPagesText.pagePlace(page: 0, of: 3) == "page 1 of 3")
        #expect(LessonPagesText.pagePlace(page: 1, of: 0) == nil)
    }

    @Test("The place line leaves out what the lesson doesn't have")
    func placeLine() {
        #expect(LessonPagesText.placeLine(time: "9:00 AM", subject: "Geometry", strand: "Circles · 3 of 7")
            == "9:00 AM · Geometry · Circles · 3 of 7")
        #expect(LessonPagesText.placeLine(time: nil, subject: "Geometry", strand: " ") == "Geometry")
        #expect(LessonPagesText.placeLine(time: nil, subject: nil, strand: nil) == nil)
    }

    // MARK: - The file holder

    @Test("Pages that can't be found say so plainly, and close cleanly")
    func missingFile() async {
        let file = LessonPagesFile()
        let id = UUID()
        await file.open(nil, id: id)
        guard case .unavailable(let message) = file.phase else {
            Issue.record("Expected the pages to be unavailable")
            return
        }
        #expect(message == LessonPagesFile.notFoundMessage)
        #expect(file.openID == id)
        file.close()
        #expect(file.openID == nil)
        #expect(file.document == nil)
    }

    @Test("A file that isn't there on disk is unavailable, not a crash")
    func goneFile() async {
        let file = LessonPagesFile()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).pdf")
        await file.open(url, id: UUID())
        if case .unavailable = file.phase {} else {
            Issue.record("Expected the pages to be unavailable")
        }
    }
}
