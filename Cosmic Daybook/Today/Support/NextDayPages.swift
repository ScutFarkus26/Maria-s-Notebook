// NextDayPages.swift
// Print tomorrow's pages (plan "Library essentials", Step 1): the lessons
// planned for the next school day after today, in that day's order, each
// with its pages by the one rule (`LessonPlanDocument`), joined into one PDF
// and printed once. Only PDFs print; a lesson with no pages, or pages that
// aren't a PDF, is counted and named in the message instead.

import CoreData
import Foundation
import PDFKit

enum NextDayPages {
    /// One lesson of the day and the PDF it prints, if any.
    struct Entry {
        let lesson: CDLesson
        /// The lesson's pages when they are a PDF; nil when it has none, or
        /// they are another kind of file.
        let pdf: CDLessonAttachment?
    }

    /// The next school day after `today` (never `today` itself, even before
    /// school starts): weekends and days off skipped (`SchoolCalendarService`).
    static func day(after today: Date, context: NSManagedObjectContext) -> Date {
        SchoolCalendarService.shared.nextSchoolDaySync(after: today, using: context)
    }

    /// The lessons planned for `day`, in the day's order (set times first,
    /// then the saved hand order: `TodayAgendaBuilder.buildAgenda`), each
    /// lesson once even when two groups have it.
    static func lessons(on day: Date, context: NSManagedObjectContext) -> [CDLesson] {
        let start = AppCalendar.startOfDay(day)
        let assignments = TodayDataFetcher.fetchLessons(
            day: start, nextDay: AppCalendar.dayStart(after: start), context: context
        )
        let agenda = TodayAgendaBuilder.buildAgenda(lessons: assignments, day: start, context: context)
        var seen = Set<UUID>()
        let orderedIDs = agenda.compactMap { item -> UUID? in
            guard case .lesson(let assignment) = item else { return nil }
            let id = assignment.resolvedLessonID
            return seen.insert(id).inserted ? id : nil
        }
        guard !orderedIDs.isEmpty else { return [] }
        let request = CDFetchRequest(CDLesson.self)
        request.predicate = NSPredicate(format: "id IN %@", orderedIDs)
        let byID = Dictionary(
            context.safeFetch(request).compactMap { lesson in lesson.id.map { ($0, lesson) } },
            uniquingKeysWith: { first, _ in first }
        )
        return orderedIDs.compactMap { byID[$0] }
    }

    /// Each lesson with the PDF it prints, in order.
    static func entries(for lessons: [CDLesson]) -> [Entry] {
        lessons.map { lesson in
            let pages = LessonPlanDocument.attachment(for: lesson)
            return Entry(lesson: lesson, pdf: pages.flatMap { LessonPlanDocument.isPDF($0) ? $0 : nil })
        }
    }

    /// What to tell the guide after asking to print: how many lessons'
    /// pages went to the printer, how many had none to print, and how many
    /// PDFs couldn't be opened (`unreadable`, counted apart from those).
    /// `dayName` is `TodayBumpDay.name`'s: "tomorrow", "Monday", "Mon, Oct 12".
    static func message(dayName: String, lessonCount: Int, printed: Int, unreadable: Int = 0) -> String {
        guard lessonCount > 0 else { return "Nothing is planned for \(dayName) yet, so there's nothing to print." }
        let planned = lessonCount == 1
            ? "the lesson planned for \(dayName)" : "the \(lessonCount) lessons planned for \(dayName)"
        let missing = lessonCount - printed - unreadable
        if printed == 0, unreadable == 0 {
            return lessonCount == 1
                ? "The lesson planned for \(dayName) has no pages yet, so there's nothing to print."
                : "None of \(planned) have pages yet, so there's nothing to print."
        }
        var text: String
        if printed == 0 {
            text = lessonCount == 1 ? "There's nothing to print for \(planned)."
                : "There's nothing to print for any of \(planned)."
        } else if printed == lessonCount {
            text = "Printing the pages for \(planned)."
        } else {
            text = "Printing the pages for \(printed) of \(planned)."
        }
        if printed < lessonCount, missing > 0 {
            text += missing == 1 ? " 1 has no pages yet." : " \(missing) have no pages yet."
        }
        if unreadable > 0 {
            text += unreadable == 1
                ? " 1 file couldn't be opened; it may still be downloading from iCloud."
                : " \(unreadable) files couldn't be opened; they may still be downloading from iCloud."
        }
        return text
    }

    /// Finds the next school day's pages, joins them into one PDF and opens
    /// the print UI once. Returns the sentence to show.
    static func printNextDay(today: Date = Date(), context: NSManagedObjectContext) async -> String {
        let day = day(after: today, context: context)
        let dayName = TodayBumpDay.name(for: day, today: today, calendar: AppCalendar.shared)
        return await print(lessons(on: day, context: context), dayName: dayName)
    }

    /// The PDFs of `lessons`' pages in order, and how many couldn't be
    /// opened. A lesson with no PDF adds nothing.
    static func documents(for lessons: [CDLesson]) async -> (documents: [PDFDocument], unreadable: Int) {
        var documents: [PDFDocument] = []
        var unreadable = 0
        for entry in entries(for: lessons) {
            guard let pdf = entry.pdf else { continue }
            guard let url = LessonPlanDocument.fileURL(of: pdf),
                  let document = await PDFPrinting.loadDocument(at: url) else {
                unreadable += 1
                continue
            }
            documents.append(document)
        }
        return (documents, unreadable)
    }

    /// Prints `lessons`' pages in one job and returns the sentence to show.
    static func print(_ lessons: [CDLesson], dayName: String) async -> String {
        let (documents, unreadable) = await documents(for: lessons)
        let text = message(
            dayName: dayName, lessonCount: lessons.count, printed: documents.count, unreadable: unreadable
        )
        guard !documents.isEmpty else { return text }
        let combined = PDFPrinting.combined(documents)
        guard PDFPrinting.present(combined, jobName: "Lesson pages for \(dayName)") else {
            return "Couldn't open the print window. Try again."
        }
        return text
    }

    /// Prints and tells the guide in a toast: the one entry the Today toolbar
    /// button and the File menu command share.
    static func printAndTell(context: NSManagedObjectContext) async {
        let text = await printNextDay(context: context)
        ToastService.shared.showInfo(text, duration: 4)
    }
}
