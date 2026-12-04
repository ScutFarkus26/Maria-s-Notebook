import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The rules behind the child's Overview (students essentials item 16): the
/// area strip's overdue flag, which observation is "about her", and this
/// month's attendance line.
@Suite("Student overview")
@MainActor
struct StudentOverviewSummaryTests {

    // MARK: - Area strip

    @Test("Five school days without a lesson flags an area; four don't")
    func overdueRule() throws {
        let monday = try CoreDataTestHelpers.day("2026-11-30")
        let tiles = StudentAreaStrip.tiles(
            given: [
                ("Mathematics", try CoreDataTestHelpers.day("2026-11-23")),
                (" math ", try CoreDataTestHelpers.day("2026-11-10")),
                ("Language", try CoreDataTestHelpers.day("2026-11-24")),
                ("Botany", try CoreDataTestHelpers.day("2026-11-27")),
                ("Art", try CoreDataTestHelpers.day("2026-10-01"))
            ],
            planned: [
                ("Geography", monday),
                ("Geography", try CoreDataTestHelpers.day("2026-12-02")),
                ("Biology", try CoreDataTestHelpers.day("2026-12-01"))
            ],
            schoolDaysSince: { date in
                // Weekdays from the lesson's day up to Monday the 30th.
                var count = 0
                var day = date
                while day < monday {
                    if !AppCalendar.shared.isDateInWeekend(day) { count += 1 }
                    day = AppCalendar.addingDays(1, to: day)
                }
                return count
            }
        )
        #expect(tiles.map(\.area) == ["Math", "Geometry", "Language", "Biology", "Geography", "History"])
        let byArea = Dictionary(uniqueKeysWithValues: tiles.map { ($0.area, $0) })

        // Math: the later of two lessons, a week ago Monday: five school days, overdue.
        #expect(byArea["Math"]?.lastGiven == (try CoreDataTestHelpers.day("2026-11-23")))
        #expect(byArea["Math"]?.schoolDaysSince == 5)
        #expect(byArea["Math"]?.isOverdue == true)
        // Language: a week ago Tuesday, six calendar days but four school days.
        #expect(byArea["Language"]?.schoolDaysSince == 4)
        #expect(byArea["Language"]?.isOverdue == false)
        // Botany counts as Biology; its next lesson is the earliest planned.
        #expect(byArea["Biology"]?.schoolDaysSince == 1)
        #expect(byArea["Biology"]?.next == (try CoreDataTestHelpers.day("2026-12-01")))
        #expect(byArea["Geography"]?.next == monday)
        // Never given: not flagged. Art isn't on the strip.
        #expect(byArea["Geometry"]?.lastGiven == nil)
        #expect(byArea["Geometry"]?.isOverdue == false)
        #expect(byArea["History"]?.isOverdue == false)
        #expect(StudentAreaStrip.area(forLibraryArea: "Art") == nil)
    }

    @Test("The strip counts school days on the school calendar: weekends and days off don't count")
    func overdueOnTheSchoolCalendar() throws {
        let context = try CoreDataTestHelpers.makeContext()
        SchoolCalendarService.shared.invalidateCache()
        let monday = try CoreDataTestHelpers.day("2026-11-30")
        let lastMonday = try CoreDataTestHelpers.day("2026-11-23")
        let calendar = SchoolCalendarService.shared
        #expect(calendar.schoolDaysBetween(start: lastMonday, end: monday, using: context) == 5)

        // Thanksgiving off: four school days, not overdue.
        let holiday = CDNonSchoolDay(context: context)
        holiday.id = UUID()
        holiday.date = try CoreDataTestHelpers.day("2026-11-26")
        #expect(CoreDataTestHelpers.save(context))
        SchoolCalendarService.shared.invalidateCache()
        let tiles = StudentAreaStrip.tiles(
            given: [("Math", lastMonday)], planned: [],
            schoolDaysSince: { calendar.schoolDaysBetween(start: $0, end: monday, using: context) }
        )
        #expect(tiles.first?.schoolDaysSince == 4)
        #expect(tiles.first?.isOverdue == false)
    }

    // MARK: - Latest observation

    private func note(
        _ body: String, on iso: String, scope: NoteScope, in context: NSManagedObjectContext
    ) throws -> CDNote {
        let note = CoreDataTestHelpers.seedNote(in: context, body: body)
        note.scope = scope
        note.createdAt = try CoreDataTestHelpers.day(iso)
        return note
    }

    @Test("Her latest observation is about her; class notes after it are counted, not shown")
    func latestObservationIsHers() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let ada = UUID()
        let ben = UUID()
        _ = try note("Ada chose the long division bead frame.", on: "2026-11-20", scope: .student(ada), in: context)
        let group = try note(
            "Ada and Ben checked each other's work.", on: "2026-11-27", scope: .students([ada, ben]), in: context
        )
        // Not hers: Ben's own, the class's, the app's, and a calendar day's note.
        _ = try note("Ben finished the map.", on: "2026-11-30", scope: .student(ben), in: context)
        _ = try note("The class planted bulbs.", on: "2026-11-28", scope: .all, in: context)
        _ = try note("Everyone gave a report.", on: "2026-12-01", scope: .all, in: context)
        let promoted = try note("Promoted from Lower to Upper.", on: "2026-12-02", scope: .student(ada), in: context)
        promoted.reportedBy = CDNote.appReporter
        let dayNote = try note("Fire drill at 10.", on: "2026-11-29", scope: .all, in: context)
        dayNote.schoolDayOverrideID = UUID().uuidString
        let older = try note("The class sang.", on: "2026-11-25", scope: .all, in: context)
        #expect(CoreDataTestHelpers.save(context))

        let notes = context.safeFetch(CDFetchRequest(CDNote.self))
        let observation = try #require(StudentLatestObservation.latest(among: notes, about: ada))
        #expect(observation.body == group.body)
        #expect(observation.date == group.createdAt)
        // The two class notes after the 27th; not the earlier one, the day
        // note, Ben's or the app's.
        #expect(observation.classNotesSince == 2)
        #expect(older.createdAt.map { $0 < observation.date } == true)

        // A child with only class notes about her day has no observation.
        #expect(StudentLatestObservation.latest(among: notes, about: UUID()) == nil)
    }

    // MARK: - Attendance this month

    private func mark(
        _ status: AttendanceStatus, on iso: String, for studentID: UUID, in context: NSManagedObjectContext
    ) throws -> CDAttendanceRecord {
        let record = CoreDataTestHelpers.seedAttendance(
            in: context, studentID: studentID, date: try CoreDataTestHelpers.day(iso)
        )
        record.status = status
        return record
    }

    @Test("A duplicated day counts once, and late then left early is still late")
    func attendanceMonthCounts() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let ora = UUID()
        // Two devices marked the 3rd late before syncing: one late day.
        _ = try mark(.tardy, on: "2026-11-03", for: ora, in: context)
        _ = try mark(.tardy, on: "2026-11-03", for: ora, in: context)
        // Absent twice on the 5th the same way: one day missed.
        _ = try mark(.absent, on: "2026-11-05", for: ora, in: context)
        _ = try mark(.absent, on: "2026-11-05", for: ora, in: context)
        // Came late on the 9th, then left early: late, and in the room.
        let lateThenLeft = try mark(.leftEarly, on: "2026-11-09", for: ora, in: context)
        lateThenLeft.statusBeforeLeavingRaw = AttendanceStatus.tardy.rawValue
        // On time on the 10th, then left early: in the room, not late.
        let onTimeThenLeft = try mark(.leftEarly, on: "2026-11-10", for: ora, in: context)
        onTimeThenLeft.statusBeforeLeavingRaw = AttendanceStatus.present.rawValue
        _ = try mark(.present, on: "2026-11-11", for: ora, in: context)
        #expect(CoreDataTestHelpers.save(context))

        let records = context.safeFetch(CDFetchRequest(CDAttendanceRecord.self)).deduplicatedPerStudentDay()
        let today = try CoreDataTestHelpers.day("2026-11-12")
        let month = StudentAttendanceMonth.summary(
            records: records, schoolDaysBeforeToday: 8, todayIsSchoolDay: true, today: today
        )
        #expect(month.attended == 4)
        #expect(month.late == 2)
        // Today isn't marked yet, so it isn't counted as a day.
        #expect(month.schoolDays == 8)
        #expect(month.line == "4 of 8 school days · 2 late in November")
    }

    @Test("Today counts once she is marked; no late days leaves late out")
    func attendanceToday() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let ada = UUID()
        _ = try mark(.present, on: "2026-12-01", for: ada, in: context)
        _ = try mark(.present, on: "2026-12-02", for: ada, in: context)
        #expect(CoreDataTestHelpers.save(context))
        let records = context.safeFetch(CDFetchRequest(CDAttendanceRecord.self))
        let today = try CoreDataTestHelpers.day("2026-12-02")
        let marked = StudentAttendanceMonth.summary(
            records: records, schoolDaysBeforeToday: 1, todayIsSchoolDay: true, today: today
        )
        #expect(marked.line == "2 of 2 school days in December")
        let weekend = StudentAttendanceMonth.summary(
            records: records, schoolDaysBeforeToday: 1, todayIsSchoolDay: false, today: today
        )
        #expect(weekend.schoolDays == 1)
    }

    @Test("The loader reads this month on the school calendar, from her own records")
    func loaderAttendance() throws {
        let context = try CoreDataTestHelpers.makeContext()
        SchoolCalendarService.shared.invalidateCache()
        let ada = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada", lastName: "Marsh", level: .upper)
        let adaID = try #require(ada.id)
        _ = try mark(.present, on: "2026-11-02", for: adaID, in: context)
        _ = try mark(.tardy, on: "2026-11-30", for: adaID, in: context)
        // A classmate's mark and last month's aren't hers.
        _ = try mark(.absent, on: "2026-11-03", for: UUID(), in: context)
        _ = try mark(.present, on: "2026-10-30", for: adaID, in: context)
        #expect(CoreDataTestHelpers.save(context))

        let monday = try CoreDataTestHelpers.day("2026-11-30")
        let now = try #require(AppCalendar.shared.date(byAdding: .hour, value: 10, to: monday))
        let summary = StudentOverviewLoader.load(student: ada, plans: .init(readsUpNext: false), in: context, now: now)
        // Twenty weekdays before Monday the 30th, and today, marked.
        #expect(summary.attendance?.schoolDays == 21)
        #expect(summary.attendance?.attended == 2)
        #expect(summary.attendance?.late == 1)
        #expect(summary.todayStatus == .tardy)
        #expect(StudentOverviewWords.today(.tardy) == "Came late today")
    }
}
