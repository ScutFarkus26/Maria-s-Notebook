import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The one rule for a lesson's pages (`LessonPlanDocument`, plan "Library
/// essentials", Step 1): the star when it points at a file the lesson
/// reaches, else the newest remade album pages, else the first PDF.
@Suite("Lesson plan document")
@MainActor
struct LessonPlanDocumentTests {

    private struct Scratch {
        let context: NSManagedObjectContext
        let lesson: CDLesson

        init() throws {
            context = try CoreDataTestHelpers.makeContext()
            lesson = CoreDataTestHelpers.seedLesson(
                in: context, name: "Area of a Circle", area: "Geometry", sequence: "Circle"
            )
            lesson.id = UUID()
        }

        @discardableResult
        func file(
            _ name: String, type: String = "pdf", attached: TimeInterval,
            scope: AttachmentScope = .lesson, on holder: CDLesson? = nil
        ) -> CDLessonAttachment {
            let attachment = CDLessonAttachment(context: context)
            attachment.fileName = name + "." + type
            attachment.fileType = type
            attachment.attachedAt = Date(timeIntervalSince1970: 1_790_000_000 + attached)
            attachment.scope = scope
            attachment.lesson = holder ?? lesson
            return attachment
        }
    }

    @Test("A title ending 'remade album pages' counts in any case, spaces trimmed; other titles don't")
    func remadePagesTitles() {
        #expect(LessonPlanDocument.isRemadePages(title: "Area of a Circle — remade album pages"))
        #expect(LessonPlanDocument.isRemadePages(title: "Area of a Circle — Remade Album Pages  "))
        #expect(LessonPlanDocument.isRemadePages(title: "remade album pages"))
        #expect(!LessonPlanDocument.isRemadePages(title: "Remade album pages, draft"))
        #expect(!LessonPlanDocument.isRemadePages(title: "Area of a Circle"))
    }

    @Test("The starred file wins over remade pages and PDFs")
    func starWins() throws {
        let scratch = try Scratch()
        let starred = scratch.file("Worksheet", type: "png", attached: 0)
        scratch.file("Area of a Circle — remade album pages", attached: 100)
        scratch.lesson.primaryAttachmentIDUUID = starred.id

        #expect(LessonPlanDocument.attachment(for: scratch.lesson) === starred)
        #expect(LessonPlanDocument.hasValidStar(scratch.lesson))
    }

    @Test("A star pointing at a missing file falls back to the newest remade album pages")
    func missingStarFallsBack() throws {
        let scratch = try Scratch()
        scratch.file("Old notes", attached: 0)
        scratch.file("Area of a Circle — remade album pages", attached: 50)
        let newest = scratch.file("Area of a Circle — Remade Album Pages", attached: 100)
        scratch.lesson.primaryAttachmentIDUUID = UUID()

        #expect(!LessonPlanDocument.hasValidStar(scratch.lesson))
        #expect(LessonPlanDocument.attachment(for: scratch.lesson) === newest)
    }

    @Test("With no star and no remade pages, the earliest PDF is the pages; images don't count")
    func firstPDF() throws {
        let scratch = try Scratch()
        scratch.file("Photo of the work", type: "jpg", attached: 0)
        let first = scratch.file("Album write-up", attached: 10)
        scratch.file("Follow-up cards", attached: 20)

        #expect(LessonPlanDocument.attachment(for: scratch.lesson) === first)
        #expect(LessonPlanDocument.hasPages(scratch.lesson))
    }

    @Test("A lesson with only images, or nothing, has no pages")
    func noPages() throws {
        let scratch = try Scratch()
        #expect(LessonPlanDocument.attachment(for: scratch.lesson) == nil)
        #expect(!LessonPlanDocument.hasPages(scratch.lesson))
        scratch.file("Photo", type: "jpg", attached: 0)
        #expect(LessonPlanDocument.attachment(for: scratch.lesson) == nil)
        #expect(!TodayLessonsLoader.hasPlanDocument(scratch.lesson))
    }

    @Test("An area-wide PDF doesn't count as the lesson's pages, but a star on it does")
    func wideFilesOnlyByStar() throws {
        let scratch = try Scratch()
        let other = CoreDataTestHelpers.seedLesson(
            in: scratch.context, name: "Circumference", area: "Geometry", sequence: "Circle"
        )
        other.id = UUID()
        let wide = scratch.file("Geometry overview", attached: 0, scope: .area, on: other)

        #expect(LessonPlanDocument.attachment(for: scratch.lesson) == nil)
        scratch.lesson.primaryAttachmentIDUUID = wide.id
        #expect(LessonPlanDocument.attachment(for: scratch.lesson) === wide)
    }

    @Test("The retired old pages slot no longer counts, for the rule or the row's button")
    func oldPagesSlot() throws {
        let scratch = try Scratch()
        scratch.lesson.pagesFileRelativePath = "Geometry/Circle/Area.pages"
        #expect(LessonPlanDocument.attachment(for: scratch.lesson) == nil)
        #expect(!LessonPlanDocument.hasPages(scratch.lesson))
        #expect(!TodayLessonsLoader.hasPlanDocument(scratch.lesson))
    }
}
