import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The Jewish school add-on (docs/Plans/Plan - Jewish school add-on.md): the
/// switch and what it hides, the chag dates, lesson links and adapted
/// lessons, the This week model, and Claude's `parsha_week` and
/// `update_lesson` parsha links.
@Suite("Jewish school add-on")
@MainActor
struct JewishSchoolAddOnTests {

    private func ymd(_ date: Date?) -> [Int] {
        guard let date else { return [] }
        let parts = HebrewParshaService.gregorian.dateComponents([.year, .month, .day], from: date)
        return [parts.year ?? 0, parts.month ?? 0, parts.day ?? 0]
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        try #require(HebrewParshaService.gregorian.date(from: DateComponents(year: year, month: month, day: day)))
    }

    // MARK: - The switch

    @Test("A switch never set follows whether the notebook has Hebrew data")
    func unsetFollowsHebrewData() {
        let withData = JudaicAddOnFlags.resolve(stored: { _ in nil }, hasHebrewData: true)
        #expect(withData == .allOn)
        let fresh = JudaicAddOnFlags.resolve(stored: { _ in nil }, hasHebrewData: false)
        #expect(fresh == .allOff)
    }

    @Test("Off hides every part; a part's own switch hides just that part")
    func switchesGateParts() {
        let off = JudaicAddOnFlags.resolve(
            stored: { $0 == JudaicAddOnFlags.enabledKey ? false : true }, hasHebrewData: true
        )
        #expect(off == .allOff)
        for part in JudaicAddOnFlags.Part.allCases {
            let flags = JudaicAddOnFlags.resolve(
                stored: { key in key == part.key ? false : nil }, hasHebrewData: true
            )
            #expect(flags.isEnabled)
            #expect(!flags.shows(part), "\(part) should be off")
            for other in JudaicAddOnFlags.Part.allCases where other != part {
                #expect(flags.shows(other), "\(other) should stay on")
            }
        }
        let turnedOn = JudaicAddOnFlags.resolve(
            stored: { $0 == JudaicAddOnFlags.enabledKey ? true : nil }, hasHebrewData: false
        )
        #expect(turnedOn == .allOn)
    }

    @Test("The switches sync through iCloud key-value settings")
    func switchesAreSynced() {
        #expect(SyncedPreferencesStore.shared.isSynced(key: JudaicAddOnFlags.enabledKey))
        for part in JudaicAddOnFlags.Part.allCases {
            #expect(SyncedPreferencesStore.shared.isSynced(key: part.key))
        }
    }

    @Test("Hebrew data: a link, a lesson's parsha or a child born after sunset; none in a fresh notebook")
    func hebrewDataIsDetected() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Rivers", area: "Geography")
        #expect(!ParshaConnectionService.notebookHasHebrewData(in: context))
        try ParshaConnectionService.link(lesson, to: "miketz", note: nil, in: context)
        #expect(ParshaConnectionService.notebookHasHebrewData(in: context))
    }

    @Test("Hebrew date off leaves the Schedules line to the day alone")
    func headerLineWithoutHebrew() throws {
        let day = try date(2025, 12, 15)
        let plain = HebrewDateText.headerLine(for: day, locale: Locale(identifier: "en_US"), includesHebrew: false)
        let full = HebrewDateText.headerLine(for: day, locale: Locale(identifier: "en_US"))
        #expect(!plain.contains("·"))
        #expect(full.hasPrefix(plain) && full.count > plain.count)
        #expect(!ScheduleText.weekLine(monday: day, includesParsha: false).contains("·"))
    }

    // MARK: - Chag dates

    @Test(
        "Chagim in 5786, a plain year (diaspora dates, daytime)",
        arguments: [
            ("rosh-hashanah", [2025, 9, 23]), ("yom-kippur", [2025, 10, 2]), ("sukkot", [2025, 10, 7]),
            ("simchat-torah", [2025, 10, 15]), ("chanukah", [2025, 12, 15]), ("tu-bishvat", [2026, 2, 2]),
            ("purim", [2026, 3, 3]), ("pesach", [2026, 4, 2]), ("lag-baomer", [2026, 5, 5]),
            ("shavuot", [2026, 5, 22]), ("tisha-bav", [2026, 7, 23])
        ]
    )
    func plainYearDates(key: String, expected: [Int]) {
        #expect(ymd(ChagCalendar.occurrence(of: key, inHebrewYear: 5786)?.start) == expected)
    }

    @Test("In a leap year Purim is in Adar II, and Pesach follows it")
    func leapYearDates() {
        #expect(HebrewDateText.isLeapYear(5784))
        #expect(ymd(ChagCalendar.occurrence(of: "purim", inHebrewYear: 5784)?.start) == [2024, 3, 24])
        #expect(ymd(ChagCalendar.occurrence(of: "pesach", inHebrewYear: 5784)?.start) == [2024, 4, 23])
        #expect(ymd(ChagCalendar.occurrence(of: "chanukah", inHebrewYear: 5784)?.start) == [2023, 12, 8])
    }

    @Test("Tisha B'Av on Shabbat moves to Sunday")
    func tishaBavMoves() {
        // 9 Av 5785 was Shabbat, August 2, 2025.
        #expect(ymd(ChagCalendar.occurrence(of: "tisha-bav", inHebrewYear: 5785)?.start) == [2025, 8, 3])
    }

    @Test("Chanukah runs eight days across the end of Kislev, and counts its days")
    func chanukahDays() throws {
        let chanukah = try #require(ChagCalendar.occurrence(of: "chanukah", inHebrewYear: 5786))
        #expect(ymd(chanukah.end) == [2025, 12, 22])
        #expect(chanukah.dayNumber(on: try date(2025, 12, 18)) == 4)
        #expect(chanukah.dayNumber(on: try date(2025, 12, 23)) == nil)
        let week = try ChagCalendar.occurrences(from: date(2025, 12, 14), through: date(2025, 12, 20))
        #expect(week.map(\.chag.key) == ["chanukah"])
    }

    @Test("The next occurrence skips one that has ended")
    func nextOccurrence() throws {
        let next = ChagCalendar.next("purim", onOrAfter: try date(2026, 3, 10))
        #expect(ymd(next?.start) == [2027, 3, 23])
    }

    // MARK: - Links

    @Test("A key resolves from its name, ignoring capitals, spaces and dashes")
    func keysResolve() {
        #expect(ParshaLinkKey.resolve("Miketz") == "miketz")
        #expect(ParshaLinkKey.resolve("tu bishvat") == "tu-bishvat")
        #expect(ParshaLinkKey.resolve("Chanukah") == "chanukah")
        #expect(ParshaLinkKey.resolve("pesach") == "pesach")
        #expect(ParshaLinkKey.resolve("Thanksgiving") == nil)
    }

    @Test("Link, link again with a new note, and unlink")
    func linkLifecycle() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Rivers", area: "Geography")
        let first = try ParshaConnectionService.link(lesson, to: "Miketz", note: "The Nile", in: context)
        #expect(first.isNew)
        #expect(first.connection.kind == CDParshaConnection.Kind.parsha.rawValue)
        let again = try ParshaConnectionService.link(lesson, to: "miketz", note: "Pharaoh's river", in: context)
        #expect(!again.isNew)
        #expect(ParshaConnectionService.connections(of: lesson).map(\.note) == ["Pharaoh's river"])
        try ParshaConnectionService.link(lesson, to: "chanukah", note: nil, in: context)
        #expect(ParshaConnectionService.connections(of: lesson).map(\.key) == ["miketz", "chanukah"])
        #expect(ParshaConnectionService.unlink(lesson, from: "miketz", in: context))
        #expect(!ParshaConnectionService.unlink(lesson, from: "miketz", in: context))
        #expect(CoreDataTestHelpers.save(context))
        #expect(ParshaConnectionService.connections(of: lesson).map(\.key) == ["chanukah"])
    }

    @Test("An unknown key or a note for you is refused")
    func refusals() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Rivers", area: "Geography")
        #expect(throws: ParshaConnectionService.LinkError.unknownKey("thanksgiving")) {
            try ParshaConnectionService.link(lesson, to: "Thanksgiving", note: nil, in: context)
        }
        lesson.isTeacherNote = true
        #expect(throws: ParshaConnectionService.LinkError.notGivable("Rivers")) {
            try ParshaConnectionService.link(lesson, to: "miketz", note: nil, in: context)
        }
    }

    @Test("An adapted lesson is filed right after its album lesson, and says so")
    func adaptedLessonPlacement() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let names = ["Fundamental Needs", "Migration", "Shelter"]
        let lessons = names.enumerated().map { index, name in
            let lesson = CoreDataTestHelpers.seedLesson(in: context, name: name, area: "History", sequence: "Needs")
            lesson.orderInSequence = Int64(index + 1)
            return lesson
        }
        let adapted = try AdaptedLessons.make(
            after: lessons[0], named: AdaptedLessons.suggestedName(for: lessons[0]), in: context
        )
        #expect(adapted.name == "Fundamental Needs through a Jewish lens")
        #expect(AdaptedLessons.isAdapted(adapted))
        #expect(AdaptedLessons.base(of: adapted) === lessons[0])
        let order = ([adapted] + lessons).sorted { $0.orderInSequence < $1.orderInSequence }.map(\.name)
        #expect(order == ["Fundamental Needs", "Fundamental Needs through a Jewish lens", "Migration", "Shelter"])
        #expect(AdaptedLessons.mark(for: adapted) == "Adapted")
        try ParshaConnectionService.link(adapted, to: "lech-lecha", note: nil, in: context)
        #expect(AdaptedLessons.mark(for: adapted) == "Adapted · Jewish lens")
        #expect(AdaptedLessons.mark(for: lessons[1]) == nil)
    }

    // MARK: - This week

    @Test("This week lists a lesson linked to its parsha, not planned, and the chag that touches it")
    func thisWeekModel() throws {
        let context = try CoreDataTestHelpers.makeContext()
        // The week of Shabbat December 20, 2025: Miketz, in Chanukah.
        let week = JewishWeek(containing: try date(2025, 12, 17))
        let key = try #require(week.parshaKey)
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Dreams", area: "Language")
        try ParshaConnectionService.link(lesson, to: key, note: "Joseph's dreams", in: context)
        let lights = CoreDataTestHelpers.seedLesson(in: context, name: "Light", area: "Art")
        try ParshaConnectionService.link(lights, to: "chanukah", note: nil, in: context)
        #expect(CoreDataTestHelpers.save(context))

        let model = ThisWeekModel.load(week: week, today: try date(2025, 12, 15), in: context)
        #expect(model.linked.map(\.lesson.name) == ["Light", "Dreams"])
        let dreams = try #require(model.linked.last)
        #expect(dreams.detail.contains("Joseph's dreams"))
        #expect(dreams.detail.contains("not planned"))
        #expect(model.headlineChag?.chag.key == "chanukah")
        #expect(model.coming.contains { $0.what.hasPrefix("Chanukah") })
    }

    // MARK: - Kodesh teacher

    /// The Sample Class as the app seeds it, on Wednesday, December 17, 2025.
    private func sampleClass() throws -> (context: NSManagedObjectContext, today: Date) {
        let source = try CoreDataTestHelpers.makeContext()
        _ = CoreDataTestHelpers.seedLesson(in: source, name: "Rivers and their work", area: "Geography")
        #expect(CoreDataTestHelpers.save(source))
        let sample = try CoreDataTestHelpers.makeContext()
        let today = try #require(
            HebrewParshaService.gregorian.date(from: DateComponents(year: 2025, month: 12, day: 17, hour: 9))
        )
        try SampleClassroomSeeder.prepare(lessonsFrom: source, sampleContext: sample, now: today)
        return (sample, today)
    }

    @Test("The Kodesh teacher is found by the Kodesh blocks she teaches, or picked by lane")
    func kodeshTeacherFound() throws {
        let (context, _) = try sampleClass()
        #expect(KodeshTeacher.lane(picked: nil, in: context)?.name == "Morah Rivka")
        // A pick from another notebook (Danny's own Morah Devora) isn't in the Sample Class.
        #expect(KodeshTeacher.lane(picked: UUID().uuidString, in: context)?.name == "Morah Rivka")
        let other = TimetableService.addPerson(named: "Mr. Levi", in: context, now: Date())
        #expect(KodeshTeacher.lane(picked: other.id?.uuidString, in: context)?.name == "Mr. Levi")
        #expect(KodeshTeacher.candidates(in: context).allSatisfy { !$0.isGuide })
    }

    @Test("A person lane named Morah Devora is found when no block is called Kodesh")
    func kodeshTeacherByName() throws {
        let context = try CoreDataTestHelpers.makeContext()
        _ = TimetableService.addPerson(named: "Art teacher", in: context, now: Date())
        _ = TimetableService.addPerson(named: "Morah Devora", in: context, now: Date())
        #expect(KodeshTeacher.lane(picked: nil, in: context)?.name == "Morah Devora")
    }

    @Test("This week's Kodesh section lists her groups by day, with who is in each")
    func kodeshWeek() throws {
        let (context, today) = try sampleClass()
        let week = try #require(KodeshWeek.load(week: JewishWeek(containing: today), picked: nil, in: context))
        #expect(week.teacherName == "Morah Rivka")
        #expect(!week.days.isEmpty)
        let monday = try #require(week.days.first)
        #expect(monday.groups.contains { $0.title == "Kodesh" })
        #expect(week.days.allSatisfy { !$0.groups.isEmpty || $0.teacherIsOut })
    }

    @Test("With the Kodesh part off her lane leaves the Schedules page; its warnings stay")
    func kodeshLaneHidden() throws {
        let (context, today) = try sampleClass()
        let rivka = try #require(KodeshTeacher.lane(picked: nil, in: context)?.id)
        let model = SchedulesPageModel(context: context, saveCoordinator: SaveCoordinator(), day: today)
        model.reload()
        #expect(model.resolved.lane(rivka) != nil)
        let warnings = model.resolved.warnings
        model.hiddenLaneIDs = [rivka]
        #expect(model.resolved.lane(rivka) == nil)
        #expect(!model.shownLanes.contains { $0.id == rivka })
        #expect(model.lanes.contains { $0.id == rivka }, "her lane is kept")
        #expect(model.resolved.warnings == warnings)
        model.hiddenLaneIDs = []
        #expect(model.resolved.lane(rivka) != nil)
    }

    // MARK: - Claude

    @Test("update_lesson links a lesson, parsha_week lists it, and unlinking takes it off")
    func mcpLinks() async throws {
        let context = try CoreDataTestHelpers.makeContext()
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Rivers of Egypt", area: "Geography")
        #expect(CoreDataTestHelpers.save(context))
        let tools = MCPNotebookTools.makeTools(context: { context })
        let update = try #require(tools.first { $0.name == "update_lesson" })
        let week = try #require(tools.first { $0.name == "parsha_week" })

        let linked = try await update.handler([
            "lesson": .string("Rivers of Egypt"), "parsha_link": .string("Miketz"),
            "parsha_note": .string("The Nile in Pharaoh's dream")
        ])
        #expect(linked.contains("linked to Miketz"))
        #expect(!context.hasChanges, "saved")

        let links = try await week.handler(["lesson": .string("Rivers of Egypt")])
        #expect(links.contains("Miketz [key miketz]"))
        #expect(links.contains("The Nile in Pharaoh's dream"))

        // Miketz's next Shabbat, read from the calendar.
        let shabbat = try #require(ParshaLinkKey.nextDate(of: "miketz", onOrAfter: try date(2025, 10, 1)))
        let day = MCPNotebookTools.isoDay.string(from: shabbat)
        let read = try await week.handler(["date": .string(day)])
        #expect(read.contains("Rivers of Egypt"))
        #expect(read.contains("not planned"))

        _ = try await update.handler(["lesson": .string("Rivers of Egypt"), "parsha_unlink": .string("miketz")])
        #expect(ParshaConnectionService.connections(of: lesson).isEmpty)
    }

    @Test("A key the notebook doesn't know is refused, and nothing changes")
    func mcpRefusesUnknownKey() async throws {
        let context = try CoreDataTestHelpers.makeContext()
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Rivers", area: "Geography")
        #expect(CoreDataTestHelpers.save(context))
        let update = try #require(MCPNotebookTools.makeTools(context: { context }).first { $0.name == "update_lesson" })
        await #expect(throws: MCPToolError.self) {
            _ = try await update.handler(["lesson": .string("Rivers"), "parsha_link": .string("Thanksgiving")])
        }
        #expect(ParshaConnectionService.connections(of: lesson).isEmpty)
    }
}
