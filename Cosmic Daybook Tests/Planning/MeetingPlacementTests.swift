import Foundation
import Testing
@testable import CosmicDaybook

/// Plan "Meetings at times": where a day's 10-minute meetings go (pinned,
/// held ahead of the lessons, or in a free gap), which due children Up next
/// books, the class meeting default and the every-day rhythm, and how a
/// booking keeps its time in `date`.
@Suite("Meeting placement")
struct MeetingPlacementTests {
    private static let ava = "A"
    private static let ben = "B"

    private static func minute(_ hour: Int, _ minute: Int = 0) -> Int { hour * 60 + minute }

    private static let monday = Date(timeIntervalSince1970: 1_797_000_000)

    /// 8:45 to 3:15, lunch 11:30-12:30.
    private static func day() -> UpNextTimingDay {
        var day = UpNextTimingDay(day: monday, start: minute(8, 45), cleanUp: minute(15, 15))
        day.classBlocks = [UpNextBusy(start: minute(11, 30), end: minute(12, 30), title: "Lunch")]
        return day
    }

    private static func lesson(_ start: Int, _ end: Int, _ children: Set<String> = []) -> PlacementLesson {
        PlacementLesson(start: start, end: end, children: children)
    }

    private func starts(_ placed: [PlacedMeeting]) -> [String: Int?] {
        Dictionary(uniqueKeysWithValues: placed.map { ($0.id, $0.start) })
    }

    // MARK: - Gaps

    @Test("An unset meeting takes the first free 10 minutes between lessons, from now")
    func firstGap() {
        let lessons = [
            Self.lesson(Self.minute(8, 45), Self.minute(9, 15)),
            Self.lesson(Self.minute(9, 15), Self.minute(9, 45)),
            Self.lesson(Self.minute(9, 55), Self.minute(10, 25))
        ]
        let placed = MeetingPlacement.place(
            [MeetingRequest(id: "M", children: [Self.ava])], day: Self.day(), lessons: lessons, from: nil
        )
        #expect(placed.first?.start == Self.minute(9, 45))
        #expect(placed.first?.how == .gap)
        // From now, a gap already gone doesn't count.
        let later = MeetingPlacement.place(
            [MeetingRequest(id: "M", children: [Self.ava])], day: Self.day(), lessons: lessons,
            from: Self.minute(9, 50)
        )
        #expect(later.first?.start == Self.minute(10, 25))
    }

    @Test("Meetings never overlap a class block or each other, and two share no stretch")
    func stepsAround() {
        let lessons = [Self.lesson(Self.minute(8, 45), Self.minute(11, 25))]
        let placed = MeetingPlacement.place(
            [MeetingRequest(id: "M1", children: [Self.ava]), MeetingRequest(id: "M2", children: [Self.ben])],
            day: Self.day(), lessons: lessons, from: nil
        )
        // 11:25 to 11:35 runs into lunch, so after lunch, one after the other.
        #expect(starts(placed) == ["M1": Self.minute(12, 30), "M2": Self.minute(12, 40)])
    }

    @Test("A child away in a group, or absent, isn't met then")
    func childAway() {
        var day = Self.day()
        day.childrenBusy = [
            UpNextBusy(start: Self.minute(8, 45), end: Self.minute(10), title: "Kodesh", children: [Self.ava])
        ]
        day.absent = [Self.ben]
        let placed = MeetingPlacement.place(
            [MeetingRequest(id: "M1", children: [Self.ava]), MeetingRequest(id: "M2", children: [Self.ben])],
            day: day, lessons: [], from: nil
        )
        #expect(placed.first { $0.id == "M1" }?.start == Self.minute(10))
        #expect(placed.first { $0.id == "M2" }?.how == .away)
    }

    @Test("No free stretch before clean-up: no place, and no lesson moves")
    func noRoom() {
        let lessons = [
            Self.lesson(Self.minute(8, 45), Self.minute(11, 30)), Self.lesson(Self.minute(12, 30), Self.minute(15, 10))
        ]
        let placed = MeetingPlacement.place(
            [MeetingRequest(id: "M", children: [Self.ava])], day: Self.day(), lessons: lessons, from: nil
        )
        #expect(placed.first?.start == nil)
        #expect(placed.first?.how == .noRoom)
    }

    // MARK: - Pinned and held

    @Test("A pinned meeting stays at its time; a held one takes the first free stretch from the day's start")
    func pinnedAndHeld() {
        let requests = [
            MeetingRequest(id: "P", children: [Self.ava], setMinute: Self.minute(8, 45)),
            MeetingRequest(id: "H", children: [Self.ben], holdsTime: true)
        ]
        let holds = MeetingPlacement.holds(requests, day: Self.day())
        #expect(starts(holds) == ["P": Self.minute(8, 45), "H": Self.minute(8, 55)])
        #expect(holds.first { $0.id == "H" }?.how == .held)
    }

    @Test("Held and pinned meetings reach the timing rule as the guide's busy time, so lessons plan around them")
    func timingPlansAround() {
        let requests = [MeetingRequest(id: "P", children: [Self.ava], setMinute: Self.minute(9))]
        let held = MeetingPlacement.holds(requests, day: Self.day())
        let day = MeetingPlacement.applying(held, of: requests, to: Self.day())
        let list = [
            UpNextTimingItem(id: "1", children: [Self.ben], length: 15),
            UpNextTimingItem(id: "2", children: ["Cleo"], length: 30)
        ]
        let result = UpNextTiming.schedule(list, days: [day], nowMinute: nil)
        #expect(result.item("1")?.start == Self.minute(8, 45))
        // The meeting holds 9:00-9:10, so the next lesson (another child: one
        // lesson a child each half) starts after it.
        #expect(result.item("2")?.start == Self.minute(9, 10))
        // Placement reads the same minute back from the timed day.
        let placed = MeetingPlacement.place(requests, day: day, lessons: [], from: nil)
        #expect(placed.first?.start == Self.minute(9))
    }

    @Test("With no meetings, the timing rule's day is unchanged")
    func noMeetingsNoChange() {
        let day = MeetingPlacement.applying([], of: [], to: Self.day())
        #expect(day == Self.day())
    }

    @Test("Free starts for the booking chips: the first free one, then one an hour")
    func chips() {
        let lessons = [Self.lesson(Self.minute(8, 45), Self.minute(9, 30))]
        let free = MeetingPlacement.freeStarts(for: [Self.ava], day: Self.day(), busy: lessons, from: nil)
        #expect(free == [Self.minute(9, 30), Self.minute(10), Self.minute(11), Self.minute(12, 30)])
    }

    // MARK: - Up next books the due

    private func status(since: Int?, rhythm: Int?) -> MeetingRhythmStatus {
        let lastHeld: Date? = since == nil ? nil : Self.monday
        return MeetingRhythmStatus(
            lastHeld: lastHeld, schoolDaysSince: since, rhythmDays: rhythm, isDefault: true,
            isDue: MeetingRhythm.isDue(lastHeld: lastHeld, schoolDaysSince: since, rhythmDays: rhythm, epoch: nil)
        )
    }

    @Test("Up next books the children due, here and not booked; Off and not-due children aren't")
    func bookDue() {
        let due = UUID(), notDue = UUID(), off = UUID(), absent = UUID(), booked = UUID()
        let children = [
            MeetingDueBooking.Child(id: due, status: status(since: 10, rhythm: 10)),
            MeetingDueBooking.Child(id: notDue, status: status(since: 3, rhythm: 10)),
            MeetingDueBooking.Child(id: off, status: status(since: 40, rhythm: nil)),
            MeetingDueBooking.Child(id: absent, status: status(since: 12, rhythm: 10), isAbsent: true),
            MeetingDueBooking.Child(id: booked, status: status(since: 12, rhythm: 10), hasBookingAhead: true)
        ]
        #expect(MeetingDueBooking.toBook(children) == [due])
    }

    @Test("Overdue: a school day past her rhythm, or never met; an every-day child once she misses a day")
    func overdue() {
        #expect(!MeetingRhythm.isOverdue(status(since: 10, rhythm: 10)))
        #expect(MeetingRhythm.isOverdue(status(since: 11, rhythm: 10)))
        #expect(MeetingRhythm.isOverdue(status(since: nil, rhythm: 10)))
        #expect(!MeetingRhythm.isOverdue(status(since: 1, rhythm: 1)))
        #expect(MeetingRhythm.isOverdue(status(since: 2, rhythm: 1)))
        #expect(!MeetingRhythm.isOverdue(status(since: 5, rhythm: nil)))
    }

    // MARK: - The class default and every day

    @Test("The class default: new children every week only when the class meets less often")
    func classDefault() {
        #expect(MeetingRhythm.defaultDays(isNew: false, classDays: 15) == 15)
        #expect(MeetingRhythm.defaultDays(isNew: true, classDays: 15) == 5)
        #expect(MeetingRhythm.defaultDays(isNew: true, classDays: 5) == 5)
        #expect(MeetingRhythm.defaultDays(isNew: true, classDays: 1) == 1)
        #expect(MeetingRhythm.days(for: .standard, isNew: false, classDays: 20) == 20)
        #expect(MeetingSettings.classDays(stored: nil) == 10)
        #expect(MeetingSettings.classDays(stored: 0) == 10)
        #expect(MeetingSettings.classDays(stored: 5) == 5)
        #expect(MeetingRhythm.defaultTitle(isNew: true, classDays: 10) == "Default (every week while she's new)")
        #expect(MeetingRhythm.defaultTitle(isNew: true, classDays: 1) == "Default (every day)")
    }

    @Test("Every day stores 1 school day and reads back; its words")
    func everyDay() {
        #expect(MeetingRhythmChoice.everyDay.storedDays == 1)
        #expect(MeetingRhythmChoice(storedDays: 1) == .everyDay)
        #expect(MeetingRhythm.days(for: .everyDay, isNew: true) == 1)
        #expect(MeetingRhythm.words(schoolDays: 1) == "Every day")
        #expect(MeetingRhythmChoice.everyDay.title == "Every day")
    }

    @Test("Claude's meeting_rhythm takes every_day")
    func everyDayOverMCP() throws {
        #expect(try MCPNotebookTools.meetingRhythmChoice("every_day") == .everyDay)
        #expect(try MCPNotebookTools.meetingRhythmChoice("1_week") == .weeks(1))
    }

    // MARK: - The time in `date`

    @Test("A booking's time is its date's time of day; the start of the day is no set time")
    func timeInDate() {
        let calendar = AppCalendar.shared
        let day = calendar.startOfDay(for: Self.monday)
        #expect(MeetingTime.setMinute(of: day) == nil)
        let pinned = MeetingTime.date(day: day, minute: Self.minute(10, 40))
        #expect(MeetingTime.setMinute(of: pinned) == Self.minute(10, 40))
        #expect(calendar.isDate(pinned, inSameDayAs: day))
        #expect(MeetingTime.date(day: pinned, minute: nil) == day)
    }

    @Test("Claude's schedule_meeting time reads 24-hour HH:MM, or none")
    func mcpTime() throws {
        #expect(try MCPNotebookTools.meetingMinute("10:40") == Self.minute(10, 40))
        #expect(try MCPNotebookTools.meetingMinute("13:05") == Self.minute(13, 5))
        #expect(try MCPNotebookTools.meetingMinute("none") == nil)
        #expect(throws: MCPToolError.self) { try MCPNotebookTools.meetingMinute("25:00") }
        #expect(throws: MCPToolError.self) { try MCPNotebookTools.meetingMinute("ten") }
    }

    // MARK: - Today's order

    @Test("Today puts meetings among the lessons by time, noon dividing the halves; one with no time goes last")
    func todayOrder() {
        var halves = TodayDayHalves.Split<String>()
        halves.morning = ["L900", "L1000"]
        halves.afternoon = ["L1300"]
        let minutes: [String: Int] = ["L900": 540, "L1000": 600, "L1300": 780, "M940": 580, "M1230": 750]
        let placed = TodayRunningOrder.placeByTime(
            meetings: ["M1230", "M940", "MNone"], into: halves, minute: { minutes[$0] }, nowHalf: .morning
        )
        #expect(placed.morning == ["L900", "M940", "L1000", "MNone"])
        #expect(placed.afternoon == ["M1230", "L1300"])
    }
}
