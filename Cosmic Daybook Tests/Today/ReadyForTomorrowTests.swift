import CoreData
import Foundation
import PDFKit
import SwiftUI
import Testing
@testable import CosmicDaybook

/// "Ready for <day>" (plan "Ready for tomorrow"): which items Look over
/// shows and in what order, the shelf's one-of-each list, who is getting
/// ready, a slip's words, a set time inside a class block, and Friday's
/// wrap-up covering Monday.
@Suite("Ready for tomorrow")
@MainActor
struct ReadyForTomorrowTests {

    private let calendar = AppCalendar.shared

    /// Friday, December 11, 2026.
    private var friday: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 15)) ?? Date()
    }

    private func lesson(
        _ name: String, start: Int?, hasPages: Bool = true, materials: [String] = [], practice: String? = nil,
        notReady: [ReadyForTomorrow.NotReady] = [], openWork: [ReadyForTomorrow.ChildWork] = [],
        children: [UUID] = [], plan: NSManagedObjectID? = nil, id: String? = nil
    ) -> ReadyForTomorrow.Lesson {
        var lesson = ReadyForTomorrow.Lesson(
            id: id ?? name, lessonID: UUID(), name: name, fullName: name, childIDs: children, childNames: "",
            start: start, isEstimate: true, planObjectID: plan, hasPages: hasPages, materials: materials,
            practiceLine: practice
        )
        lesson.notReady = notReady
        lesson.openWork = openWork
        return lesson
    }

    // MARK: - Look over

    @Test("Look over lists lessons with no write-up, then clashes, then children not ready, then reminders")
    func lookOverOrder() {
        var ready = ReadyForTomorrow(day: friday, dayName: "Monday")
        ready.lessons = [
            lesson("Verbs", start: 13 * 60, hasPages: false),
            lesson("Fractions", start: 9 * 60 + 40, notReady: [
                .init(childName: "Noa S", readiness: .notYet, reason: "Noa S's practice is needed first.")
            ]),
            lesson("Lines", start: 10 * 60, hasPages: false)
        ]
        ready.clashes = [.init(text: "Ora K is with Morah Devora (Kodesh) during Lines.", plan: nil)]
        ready.reminders = ["To do: Call the library"]

        let items = ready.lookOver
        #expect(items.map(\.text) == [
            "Lines has no write-up yet.",
            "Verbs has no write-up yet.",
            "Ora K is with Morah Devora (Kodesh) during Lines.",
            "Not yet for Fractions: Noa S's practice is needed first.",
            "To do: Call the library"
        ])
        guard case .noPages = items[0].kind else {
            Issue.record("A lesson with no write-up offers Open lesson")
            return
        }
        #expect(items[2].kind == .clash(plan: nil))
    }

    @Test("A day with every lesson written up, ready and clear has nothing to look over")
    func nothingToLookOver() {
        var ready = ReadyForTomorrow(day: friday, dayName: "Monday")
        ready.lessons = [lesson("Fractions", start: 9 * 60)]
        #expect(ready.lookOver.isEmpty)
    }

    // MARK: - Shelf

    @Test("The shelf lists each item once, under the first lesson that needs it, and skips lessons with none")
    func shelfDedupes() {
        let groups = ReadyForTomorrow.shelf([
            ("Fractions", ["Fraction circles", "Paper ", "pencils"]),
            ("Verbs", []),
            ("Lines", ["paper", "Rulers", "Pencils"]),
            ("Clocks", ["  "])
        ])
        #expect(groups.map(\.lessonName) == ["Fractions", "Lines"])
        #expect(groups[0].items == ["Fraction circles", "Paper ", "pencils"])
        #expect(groups[1].items == ["Rulers"])
    }

    @Test("The shelf follows the lessons' times")
    func shelfInTimeOrder() {
        var ready = ReadyForTomorrow(day: friday, dayName: "Monday")
        ready.lessons = [
            lesson("Afternoon", start: 13 * 60, materials: ["Globe"]),
            lesson("Untimed", start: nil, materials: ["Map"]),
            lesson("Morning", start: 9 * 60, materials: ["Beads"])
        ]
        #expect(ready.shelf.map(\.lessonName) == ["Morning", "Afternoon", "Untimed"])
    }

    // MARK: - Getting ready

    @Test("Getting ready lists each child's open work by lesson time, and knows whether anyone else is ready")
    func gettingReady() {
        let noa = UUID()
        let eli = UUID()
        let ora = UUID()
        var ready = ReadyForTomorrow(day: friday, dayName: "Monday")
        ready.lessons = [
            lesson("Verbs", start: 13 * 60, openWork: [.init(childID: eli, childName: "Eli R", work: "Verb cards")],
                   children: [eli, ora]),
            lesson("Fractions", start: 9 * 60 + 40, openWork: [
                .init(childID: noa, childName: "Noa S", work: "Fraction book")
            ], children: [noa])
        ]
        #expect(ready.gettingReady.map(\.childName) == ["Noa S", "Eli R"])
        #expect(ready.gettingReady.first?.time == "~9:40")
        #expect(ready.someoneHasNothingOpen)

        ready.lessons.removeFirst()
        #expect(!ready.someoneHasNothingOpen)
    }

    @Test("A slip uses the lesson's practice line when the work is only named for the lesson")
    func slipWording() {
        let fractions = lesson("Fractions", start: 9 * 60, practice: "do three and check them")
        #expect(ReadyForTomorrow.slipWork("Fractions", lesson: fractions) == "Fractions: do three and check them")
        #expect(ReadyForTomorrow.slipWork("", lesson: fractions) == "Fractions: do three and check them")
        #expect(ReadyForTomorrow.slipWork("Fraction book p. 4", lesson: fractions) == "Fraction book p. 4")
        let plain = lesson("Lines", start: 9 * 60)
        #expect(ReadyForTomorrow.slipWork("Lines", lesson: plain) == "Lines")
    }

    // MARK: - Clashes and the day

    @Test("A lesson set inside lunch clashes; one before it and one with no time don't")
    func blockClash() {
        let lunch = UpNextBusy(start: 11 * 60 + 30, end: 12 * 60 + 30, title: "Lunch")
        let clashes = ReadyForTomorrow.blockClashes(lessons: [
            .init(name: "Verbs", start: 11 * 60 + 45, plan: nil),
            .init(name: "Lines", start: 11 * 60, plan: nil),
            .init(name: "Maps", start: nil, plan: nil),
            .init(name: "Clocks", start: 12 * 60 + 30, plan: nil)
        ], blocks: [lunch])
        #expect(clashes.map(\.text) == ["Verbs at 11:45 falls in Lunch."])
    }

    @Test("The day splits at noon, blocks before lessons at the same minute, untimed lessons apart")
    func dayLines() {
        var ready = ReadyForTomorrow(day: friday, dayName: "Monday")
        ready.lessons = [lesson("Verbs", start: 13 * 60), lesson("Maps", start: nil), lesson("Lines", start: 9 * 60)]
        ready.blocks = [
            .init(id: "quiet", start: 13 * 60, time: "1:00–1:30", title: "Quiet time", detail: "", isBlock: true),
            .init(id: "kodesh", start: 9 * 60, time: "9:00–10:00", title: "Kodesh", detail: "Ora K", isBlock: true)
        ]
        #expect(ready.morning.map(\.title) == ["Kodesh", "Lines"])
        #expect(ready.afternoon.map(\.title) == ["Quiet time", "Verbs"])
        #expect(ready.untimed.map(\.name) == ["Maps"])
        #expect(ready.subtitle.hasSuffix("3 lessons · Kodesh"))
    }

    // MARK: - From the notebook

    @Test("On a Friday it covers Monday: Monday's plan, its materials, and its missing write-up")
    func fridayCoversMonday() throws {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        let monday = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 9)))
        let saturday = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 9)))
        let fractions = CoreDataTestHelpers.seedLesson(in: context, name: "Fractions", area: "Math", sequence: "F")
        fractions.id = UUID()
        fractions.materials = "Fraction circles\nPaper"
        let other = CoreDataTestHelpers.seedLesson(in: context, name: "Elsewhere", area: "Math", sequence: "E")
        other.id = UUID()
        for (lesson, day) in [(fractions, monday), (other, saturday)] {
            let plan = CDLessonAssignment(context: context)
            plan.id = UUID()
            plan.lessonID = lesson.id?.uuidString ?? ""
            plan.schedule(onDay: day, using: calendar)
        }

        let ready = ReadyForTomorrow.load(today: friday, runningList: .empty, context: context)
        #expect(calendar.isDate(ready.day, inSameDayAs: monday))
        #expect(ready.title == "Ready for Monday")
        #expect(ready.lessons.map(\.name) == ["Fractions"])
        #expect(ready.shelf.first?.items == ["Fraction circles", "Paper"])
        #expect(ready.lookOver.map(\.text).contains("Fractions has no write-up yet."))
    }

    // MARK: - Prints

    @Test("The prints draw one letter page each, and pictures of them when asked")
    func printPages() throws {
        let noa = UUID()
        var ready = ReadyForTomorrow(day: friday, dayName: "Monday")
        ready.lessons = [
            lesson("Fractions", start: 9 * 60 + 40, materials: ["Fraction circles", "Paper"],
                   practice: "do three and check them",
                   notReady: [.init(childName: "Noa S", readiness: .almost, reason: "Noa S still has practice open.")],
                   openWork: [.init(childID: noa, childName: "Noa S", work: "Fractions")], children: [noa])
        ]
        ready.blocks = [.init(id: "lunch", start: 11 * 60 + 30, time: "11:30–12:30", title: "Lunch", detail: "",
                              isBlock: true)]
        ready.reminders = ["To do: Call the library", "Overdue: Noa's form", "Day note: Fire drill",
                           "Meeting with Noa S"]
        ready.events = ["Book Club at 9:00"]
        // The day sheet is for an assistant or a sub: the calendar, never
        // the guide's own reminders.
        let sheet = try #require(UpNextDaySheet.document(pages: [AnyView(ReadyDaySheetPage(ready: ready))]))
        let sheetText = sheet.string ?? ""
        #expect(sheetText.contains("Book Club at 9:00"))
        for word in ["To do:", "Overdue:", "Day note", "Meeting with"] {
            #expect(!sheetText.contains(word), "The day sheet printed \(word)")
        }
        #expect(ready.lookOver.map(\.text).suffix(2) == ["Meeting with Noa S", "Book Club at 9:00"])

        let pages: [(String, AnyView)] = [
            ("day-sheet", AnyView(ReadyDaySheetPage(ready: ready))),
            ("set-out", AnyView(ReadySetOutPage(ready: ready))),
            ("cover", AnyView(ReadyCoverPage(lesson: ready.lessons[0]))),
            ("slips", AnyView(ReadySlipsPage(slips: ready.gettingReady, dayName: "Monday")))
        ]
        let document = try #require(UpNextDaySheet.document(pages: pages.map(\.1)))
        #expect(document.pageCount == 4)
        #expect(ready.gettingReady.first?.slipWork == "Fractions: do three and check them")

        guard let folder = ProcessInfo.processInfo.environment["READY_RENDER_DIR"] else { return }
        for (name, page) in pages {
            let renderer = ImageRenderer(content: page)
            renderer.scale = 2
            if let data = renderer.uiImage?.pngData() {
                try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
            }
        }
    }
}

// MARK: - Review fixes (2026-12-13)

extension ReadyForTomorrowTests {

    @Test("Two lessons with one name keep their own shelf, getting-ready and not-ready rows")
    func idsStayUnique() {
        let noa = UUID()
        let eli = UUID()
        var ready = ReadyForTomorrow(day: friday, dayName: "Monday")
        let notReady = ReadyForTomorrow.NotReady(childName: "Noa S", readiness: .notYet, reason: "Practice first.")
        ready.lessons = [
            lesson("Fractions", start: 9 * 60, materials: ["Circles"], notReady: [notReady, notReady],
                   openWork: [.init(childID: noa, childName: "Noa S", work: "Book")], children: [noa], id: "plan-1"),
            lesson("Fractions", start: 13 * 60, materials: ["Squares"],
                   openWork: [.init(childID: eli, childName: "Eli R", work: "Book"),
                              .init(childID: eli, childName: "Eli R", work: "Book")],
                   children: [eli], id: "plan-2")
        ]
        let shelf = ready.shelf.map(\.id)
        #expect(shelf == ["plan-1", "plan-2"])
        let gettingReady = ready.gettingReady.map(\.id)
        #expect(gettingReady.count == 3)
        #expect(Set(gettingReady).count == gettingReady.count)
        let lookOver = ready.lookOver.map(\.id)
        #expect(lookOver.count == 2)
        #expect(Set(lookOver).count == lookOver.count)
    }

    @Test("A timed event with no start reads as its name, not as an all-day one")
    func eventLines() throws {
        let nine = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 9)))
        #expect(ReadyForTomorrow.eventLine(title: "Book Club", start: nine, isAllDay: false, calendar: calendar)
            == "Book Club at 9:00")
        #expect(ReadyForTomorrow.eventLine(title: "Book Club", start: nil, isAllDay: false, calendar: calendar)
            == "Book Club")
        #expect(ReadyForTomorrow.eventLine(title: "Field trip", start: nil, isAllDay: true, calendar: calendar)
            == "All day: Field trip")
    }

    @Test("Late in the day, today's lessons still open aren't listed as the next day's")
    func todaysOpenLessonsStayToday() throws {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        let thursday = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 9)))
        let afterCleanUp = try #require(
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 15, minute: 20))
        )
        let fridayStart = calendar.startOfDay(for: friday)
        let fractions = CoreDataTestHelpers.seedLesson(in: context, name: "Fractions", area: "Math", sequence: "F")
        fractions.id = UUID()
        let verbs = CoreDataTestHelpers.seedLesson(in: context, name: "Verbs", area: "Language", sequence: "V")
        verbs.id = UUID()
        let plan = CDLessonAssignment(context: context)
        plan.id = UUID()
        plan.lessonID = fractions.id?.uuidString ?? ""
        plan.schedule(onDay: thursday, using: calendar)
        let planID = try #require(plan.id?.uuidString.uppercased())

        let picks = [
            UpNextRunningListBuilder.Pick(
                lessonID: fractions.id?.uuidString ?? "", lessonName: "Fractions", children: ["A"],
                childNames: "A", planID: planID
            ),
            UpNextRunningListBuilder.Pick(
                lessonID: verbs.id?.uuidString ?? "", lessonName: "Verbs", children: ["B"], childNames: "B"
            )
        ]
        let days = [
            UpNextTimingDay(day: calendar.startOfDay(for: thursday), start: 525, cleanUp: 915),
            UpNextTimingDay(day: fridayStart, start: 525, cleanUp: 915)
        ]
        let list = UpNextRunningListBuilder.build(
            picks: picks, ledger: .inMemory(), days: days, now: afterCleanUp, calendar: calendar
        )
        // The list itself times today's open lesson onto Friday.
        #expect(list.rows(onDay: 1).map(\.lessonName) == ["Fractions", "Verbs"])

        let ready = ReadyForTomorrow.load(today: afterCleanUp, runningList: list, context: context)
        #expect(calendar.isDate(ready.day, inSameDayAs: fridayStart))
        #expect(ready.lessons.map(\.name) == ["Verbs"])
    }
}
