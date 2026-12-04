import CoreData
import Foundation
import PDFKit
import Testing
@testable import CosmicDaybook

/// Print tomorrow's pages (plan "Library essentials", Step 1): the day's
/// lessons in the day's order, each once; which have a PDF to print; the
/// sentence that says what went; and the joined document's pages. The print
/// UI itself can't be driven from a test.
@Suite("Next day's pages")
@MainActor
struct NextDayPagesTests {

    private let calendar = AppCalendar.shared

    /// Thursday, November 12, 2026.
    private var thursday: Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: 12)) ?? Date()
    }

    private func at(_ hour: Int, second: Int = 0) -> Date {
        calendar.date(bySettingHour: hour, minute: 0, second: second, of: thursday) ?? thursday
    }

    private func lesson(_ name: String, in context: NSManagedObjectContext) -> CDLesson {
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: name, area: "Math", sequence: name)
        lesson.id = UUID()
        return lesson
    }

    @discardableResult
    private func plan(
        _ lesson: CDLesson, at scheduledFor: Date, in context: NSManagedObjectContext
    ) -> CDLessonAssignment {
        let assignment = CDLessonAssignment(context: context)
        assignment.id = UUID()
        assignment.lessonID = lesson.id?.uuidString ?? ""
        assignment.schedule(for: scheduledFor, using: calendar)
        return assignment
    }

    @discardableResult
    private func file(_ name: String, type: String, on lesson: CDLesson) -> CDLessonAttachment {
        guard let context = lesson.managedObjectContext else { preconditionFailure("The lesson has no context") }
        let attachment = CDLessonAttachment(context: context)
        attachment.id = UUID()
        attachment.fileName = name + "." + type
        attachment.fileType = type
        attachment.attachedAt = Date(timeIntervalSince1970: 1_790_000_000)
        attachment.scope = .lesson
        attachment.lesson = lesson
        return attachment
    }

    // MARK: - The day's lessons

    @Test("The day's lessons come in the day's order, each once, and other days' lessons stay out")
    func lessonsInOrder() throws {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        let lines = lesson("Lines", in: context)
        let decimals = lesson("Decimal Fractions", in: context)
        let verbs = lesson("Verbs", in: context)
        let other = lesson("Elsewhere", in: context)
        plan(decimals, at: at(9, second: 0), in: context)
        plan(lines, at: at(9, second: 1), in: context)
        plan(decimals, at: at(9, second: 2), in: context) // a second group, same lesson
        plan(verbs, at: at(14), in: context)
        plan(other, at: calendar.date(byAdding: .day, value: 1, to: at(9)) ?? thursday, in: context)

        let day = NextDayPages.lessons(on: thursday, context: context)
        #expect(day.map(\.objectID) == [decimals, lines, verbs].map(\.objectID))
    }

    @Test("A day with nothing planned has no lessons")
    func emptyDay() throws {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        #expect(NextDayPages.lessons(on: thursday, context: context).isEmpty)
    }

    @Test("Only a PDF prints: remade pages and a first PDF count, a picture or nothing don't")
    func entriesKeepPDFsOnly() throws {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        let remade = lesson("Lines", in: context)
        let remadePages = file("Lines — remade album pages", type: "pdf", on: remade)
        let picture = lesson("Verbs", in: context)
        let photo = file("Board", type: "png", on: picture)
        picture.primaryAttachmentIDUUID = photo.id
        let bare = lesson("Decimal Fractions", in: context)

        let entries = NextDayPages.entries(for: [remade, picture, bare])
        #expect(entries.count == 3)
        #expect(entries[0].pdf === remadePages)
        #expect(entries[1].pdf == nil)
        #expect(entries[2].pdf == nil)
    }

    // MARK: - The sentence

    @Test("The sentence says what printed and how many lessons had no pages")
    func messages() {
        #expect(NextDayPages.message(dayName: "tomorrow", lessonCount: 0, printed: 0)
            == "Nothing is planned for tomorrow yet, so there's nothing to print.")
        #expect(NextDayPages.message(dayName: "Monday", lessonCount: 1, printed: 0)
            == "The lesson planned for Monday has no pages yet, so there's nothing to print.")
        #expect(NextDayPages.message(dayName: "Monday", lessonCount: 4, printed: 0)
            == "None of the 4 lessons planned for Monday have pages yet, so there's nothing to print.")
        #expect(NextDayPages.message(dayName: "tomorrow", lessonCount: 1, printed: 1)
            == "Printing the pages for the lesson planned for tomorrow.")
        #expect(NextDayPages.message(dayName: "tomorrow", lessonCount: 3, printed: 3)
            == "Printing the pages for the 3 lessons planned for tomorrow.")
        #expect(NextDayPages.message(dayName: "tomorrow", lessonCount: 3, printed: 2)
            == "Printing the pages for 2 of the 3 lessons planned for tomorrow. 1 has no pages yet.")
        #expect(NextDayPages.message(dayName: "Mon, Oct 12", lessonCount: 5, printed: 1)
            == "Printing the pages for 1 of the 5 lessons planned for Mon, Oct 12. 4 have no pages yet.")
    }

    @Test("A PDF that couldn't be opened is told apart from a lesson with no pages")
    func unreadableMessages() {
        #expect(NextDayPages.message(dayName: "tomorrow", lessonCount: 3, printed: 1, unreadable: 1)
            == "Printing the pages for 1 of the 3 lessons planned for tomorrow. 1 has no pages yet."
            + " 1 file couldn't be opened; it may still be downloading from iCloud.")
        #expect(NextDayPages.message(dayName: "tomorrow", lessonCount: 2, printed: 0, unreadable: 2)
            == "There's nothing to print for any of the 2 lessons planned for tomorrow."
            + " 2 files couldn't be opened; they may still be downloading from iCloud.")
    }

    // MARK: - Joining

    @Test("Joining keeps every page of every document, in order, and leaves the originals whole")
    func combinedPages() throws {
        let first = try #require(PDFDocument(data: twoPages()))
        let second = try #require(PDFDocument(data: StudentFileThumbnailTests.makePDF(shade: 0.9)))
        let combined = PDFPrinting.combined([first, second])

        #expect(combined.pageCount == 3)
        #expect(first.pageCount == 2)
        #expect(second.pageCount == 1)
        #expect(PDFPrinting.combined([]).pageCount == 0)
    }

    /// A two-page PDF.
    private func twoPages() -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let pdf = CGContext(consumer: consumer, mediaBox: &box, nil) else { return Data() }
        for _ in 0..<2 {
            pdf.beginPDFPage(nil)
            pdf.fill(box)
            pdf.endPDFPage()
        }
        pdf.closePDF()
        return data as Data
    }
}
