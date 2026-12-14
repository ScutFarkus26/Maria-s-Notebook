// ReadyPrint.swift
// The Print… menu on "Ready for <day>" (plan "Ready for tomorrow"). Paper
// is never needed; these are for a substitute, an assistant, or a guide who
// likes a packet:
// - Day sheet: one letter page for an assistant or sub: who is absent, the
//   day by time with its blocks, and the calendar's events. No readiness or
//   private notes: no to-dos, day note or meetings.
// - Slips for the children: cut-apart slips, "Noa S · before your lesson
//   Monday at 9:40" and the work.
// - Lesson pages: each lesson's pages in one job (`NextDayPages`).
// - Everything: the day sheet, a set-out and getting-ready page, then per
//   lesson a cover followed by its pages, in time order.

import CoreData
import PDFKit
import SwiftUI

@MainActor
enum ReadyPrint {

    enum Kind: String, CaseIterable, Identifiable {
        case daySheet, slips, lessonPages, everything
        var id: String { rawValue }

        var title: String {
            switch self {
            case .daySheet: "Day Sheet for an Assistant or Sub"
            case .slips: "Slips for the Children"
            case .lessonPages: "Lesson Pages"
            case .everything: "Everything"
            }
        }
    }

    /// Opens the print window for `kind`; returns the sentence to show.
    static func print(_ kind: Kind, ready: ReadyForTomorrow, context: NSManagedObjectContext) async -> String {
        let lessons = records(of: ready, context: context)
        let job = "\(kind.title) · \(ready.dayName)"
        switch kind {
        case .lessonPages:
            return await NextDayPages.print(lessons, dayName: ready.dayName)
        case .daySheet:
            return present(UpNextDaySheet.document(pages: [AnyView(ReadyDaySheetPage(ready: ready))]), job: job,
                           done: "Printing the day sheet for \(ready.dayName).")
        case .slips:
            let slips = ready.gettingReady
            guard !slips.isEmpty else { return "No child has work to finish first, so there are no slips." }
            let pages = stride(from: 0, to: slips.count, by: ReadySlipsPage.perPage).map {
                AnyView(ReadySlipsPage(slips: Array(slips[$0..<min($0 + ReadySlipsPage.perPage, slips.count)]),
                                       dayName: ready.dayName))
            }
            return present(UpNextDaySheet.document(pages: pages), job: job,
                           done: slips.count == 1 ? "Printing 1 slip." : "Printing \(slips.count) slips.")
        case .everything:
            return await everything(ready, lessons: lessons, job: job)
        }
    }

    /// The day's lesson records in time order, each once.
    static func records(of ready: ReadyForTomorrow, context: NSManagedObjectContext) -> [CDLesson] {
        var seen = Set<UUID>()
        let ids = ready.lessonsByTime.compactMap(\.lessonID).filter { seen.insert($0).inserted }
        guard !ids.isEmpty else { return [] }
        let request = CDFetchRequest(CDLesson.self)
        request.predicate = NSPredicate(format: "id IN %@", ids)
        let byID = Dictionary(
            context.safeFetch(request).compactMap { lesson in lesson.id.map { ($0, lesson) } },
            uniquingKeysWith: { first, _ in first }
        )
        return ids.compactMap { byID[$0] }
    }

    private static func everything(
        _ ready: ReadyForTomorrow, lessons: [CDLesson], job: String
    ) async -> String {
        var parts: [PDFDocument] = []
        let front = [AnyView(ReadyDaySheetPage(ready: ready)), AnyView(ReadySetOutPage(ready: ready))]
        if let document = UpNextDaySheet.document(pages: front) { parts.append(document) }
        let byID = Dictionary(lessons.compactMap { lesson in lesson.id.map { ($0, lesson) } },
                              uniquingKeysWith: { first, _ in first })
        var unreadable = 0
        for lesson in ready.lessonsByTime {
            if let cover = UpNextDaySheet.document(pages: [AnyView(ReadyCoverPage(lesson: lesson))]) {
                parts.append(cover)
            }
            guard let record = lesson.lessonID.flatMap({ byID[$0] }) else { continue }
            let pages = await NextDayPages.documents(for: [record])
            parts += pages.documents
            unreadable += pages.unreadable
        }
        guard !parts.isEmpty else { return "Couldn't draw the pages. Try again." }
        var text = "Printing everything for \(ready.dayName)."
        if unreadable > 0 {
            text += unreadable == 1
                ? " 1 file couldn't be opened; it may still be downloading from iCloud."
                : " \(unreadable) files couldn't be opened; they may still be downloading from iCloud."
        }
        return present(PDFPrinting.combined(parts), job: job, done: text)
    }

    private static func present(_ document: PDFDocument?, job: String, done: String) -> String {
        guard let document else { return "Couldn't draw the pages. Try again." }
        return PDFPrinting.present(document, jobName: job) ? done : "Couldn't open the print window. Try again."
    }
}

// MARK: - Pages

/// One letter page's frame: the page width, margins, black on white.
private struct ReadyPage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            content
            Spacer(minLength: 0)
        }
        .font(.system(size: 11))
        .padding(36)
        .frame(width: 612, alignment: .topLeading)
        .background(Color.white)
        .foregroundStyle(.black)
    }
}

/// The day sheet for an assistant or a substitute: the day and its calendar
/// events only, never the guide's reminders (to-dos, the day note,
/// meetings), which can name children.
struct ReadyDaySheetPage: View {
    let ready: ReadyForTomorrow

    var body: some View {
        ReadyPage {
            Text(ready.day.formatted(ReadyForTomorrow.dateStyle().weekday(.wide).month(.wide).day().year()))
                .font(.title2.bold())
            ForEach(Array(ready.goodToKnow.enumerated()), id: \.offset) { Text($0.element) }
            half("Morning", ready.morning)
            half("Afternoon", ready.afternoon)
            if !ready.untimed.isEmpty {
                Text("No set time").font(.headline)
                ForEach(ready.untimed) { Text("\($0.name) — \($0.childNames)") }
            }
            if !ready.events.isEmpty {
                Text("On the calendar").font(.headline)
                ForEach(Array(ready.events.enumerated()), id: \.offset) { Text("• \($0.element)") }
            }
        }
    }

    private func half(_ title: String, _ lines: [ReadyForTomorrow.DayLine]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            if lines.isEmpty { Text("Nothing planned").foregroundStyle(.gray) }
            ForEach(lines) { line in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(line.time).monospacedDigit().frame(width: 90, alignment: .leading)
                    Text(line.title).bold(!line.isBlock)
                    Text(line.detail).foregroundStyle(.gray)
                }
                .foregroundStyle(line.isBlock ? .gray : .black)
            }
        }
    }
}

/// Everything's second page: what to set out, and who has work to finish.
struct ReadySetOutPage: View {
    let ready: ReadyForTomorrow

    var body: some View {
        ReadyPage {
            Text("Set out for \(ready.dayName)").font(.title2.bold())
            if ready.shelf.isEmpty { Text("No materials are listed.").foregroundStyle(.gray) }
            ForEach(ready.shelf) { group in
                Text(group.lessonName).font(.headline)
                ForEach(group.items, id: \.self) { Text("☐ \($0)") }
            }
            Text("Getting ready").font(.title3.bold()).padding(.top, 8)
            if ready.gettingReady.isEmpty { Text("Everyone is ready.").foregroundStyle(.gray) }
            ForEach(ready.gettingReady) { row in
                Text("☐ \(row.childName) · \(row.work) · before \(row.lessonName), \(row.time)")
            }
        }
    }
}

/// A lesson's cover in Everything, before its pages.
struct ReadyCoverPage: View {
    let lesson: ReadyForTomorrow.Lesson

    var body: some View {
        ReadyPage {
            Text(lesson.timeText).foregroundStyle(.gray)
            Text(lesson.fullName).font(.title.bold())
            if lesson.name != lesson.fullName { Text("“\(lesson.name)”").foregroundStyle(.gray) }
            Text(lesson.childNames.isEmpty ? "No children yet" : lesson.childNames).font(.headline)
            if let line = lesson.readyLine {
                Text(line)
                ForEach(Array(lesson.notReady.enumerated()), id: \.offset) { Text("• \($0.element.reason)") }
            }
            if !lesson.materials.isEmpty {
                Text("Materials").font(.headline).padding(.top, 6)
                ForEach(Array(lesson.materials.enumerated()), id: \.offset) { Text("☐ \($0.element)") }
            }
            if let practice = lesson.practiceLine {
                Text("Practice").font(.headline).padding(.top, 6)
                Text(practice)
            }
            Text("How did it go?").font(.headline).padding(.top, 12)
            HStack(spacing: 24) {
                ForEach(["Got it", "Shaky", "Not ready"], id: \.self) { Text("☐ \($0)") }
            }
            ForEach(0..<6, id: \.self) { _ in
                Rectangle().fill(Color.gray.opacity(0.5)).frame(height: 0.5).padding(.top, 22)
            }
        }
    }
}

/// Cut-apart slips, two across.
struct ReadySlipsPage: View {
    static let perPage = 10

    let slips: [ReadyForTomorrow.GettingReady]
    let dayName: String

    var body: some View {
        ReadyPage {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 0), GridItem(.flexible(), spacing: 0)], spacing: 0) {
                ForEach(slips) { slip in
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(slip.childName) · before your lesson \(dayName)\(when(slip))")
                            .font(.system(size: 10)).foregroundStyle(.gray)
                        Text(slip.slipWork).font(.system(size: 14, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
                    .padding(12)
                    .overlay(
                        Rectangle().stroke(style: StrokeStyle(lineWidth: 0.75, dash: [4, 3])).foregroundStyle(.gray)
                    )
                }
            }
        }
    }

    /// " at 9:40", the estimate's "~" left off; nothing with no time.
    private func when(_ slip: ReadyForTomorrow.GettingReady) -> String {
        slip.time.first?.isNumber == true || slip.time.hasPrefix("~")
            ? " at " + slip.time.trimmingCharacters(in: CharacterSet(charactersIn: "~")) : ""
    }
}
