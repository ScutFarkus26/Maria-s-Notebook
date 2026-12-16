import Foundation
import Testing
@testable import CosmicDaybook

/// Today in the afternoon (Danny's Today at 1:21 PM, 2026-12-16): a lesson
/// whose time has passed isn't the Next card, untimed lessons show the
/// running list's start, given lessons take no time on the running list, an
/// overdue child's passed pin is held again from now, a lesson pushed off
/// today says why, and one whole-class clash is one line.
@Suite("Today in the afternoon")
@MainActor
struct TodayAfternoonTests {

    private static func minute(_ hour: Int, _ minute: Int = 0) -> Int { hour * 60 + minute }
    private let calendar = AppCalendar.shared

    // MARK: - Time passed

    private func lesson(
        _ half: DayPeriod, set: Int? = nil, blockEnd: Int? = nil, started: Bool = false
    ) -> TodayLessonTimes.Lesson {
        TodayLessonTimes.Lesson(half: half, setMinute: set, length: 30, blockEnd: blockEnd, isStarted: started)
    }

    @Test("A lesson in the time with the other class has passed once that time ends")
    func blockPassed() {
        let inBlock = lesson(.morning, blockEnd: Self.minute(10, 45))
        let lunch = Self.minute(11, 30)
        #expect(!TodayLessonTimes.isPassed(inBlock, now: Self.minute(10, 30), morningEnds: lunch))
        #expect(TodayLessonTimes.isPassed(inBlock, now: Self.minute(10, 45), morningEnds: lunch))
        #expect(TodayLessonTimes.isPassed(inBlock, now: Self.minute(13, 21), morningEnds: lunch))
    }

    @Test("A set time has passed once it has run its length; a morning lesson once lunch starts")
    func setAndMorning() {
        let lunch = Self.minute(11, 30)
        let atTen = lesson(.morning, set: Self.minute(10))
        #expect(!TodayLessonTimes.isPassed(atTen, now: Self.minute(10, 20), morningEnds: lunch))
        #expect(TodayLessonTimes.isPassed(atTen, now: Self.minute(10, 30), morningEnds: lunch))
        let morning = lesson(.morning)
        #expect(!TodayLessonTimes.isPassed(morning, now: Self.minute(11, 29), morningEnds: lunch))
        #expect(TodayLessonTimes.isPassed(morning, now: lunch, morningEnds: lunch))
        // An afternoon lesson with no time never passes by the clock alone.
        #expect(!TodayLessonTimes.isPassed(lesson(.afternoon), now: Self.minute(15, 0), morningEnds: lunch))
        // Started, or not today: never.
        #expect(!TodayLessonTimes.isPassed(lesson(.morning, started: true), now: Self.minute(13), morningEnds: lunch))
        #expect(!TodayLessonTimes.isPassed(morning, now: nil, morningEnds: lunch))
    }

    @Test("The morning ends where the block over noon starts, else at noon")
    func morningEnds() {
        let lunch = UpNextBusy(start: Self.minute(11, 30), end: Self.minute(12, 30), title: "Lunch")
        let recess = UpNextBusy(start: Self.minute(12, 30), end: Self.minute(13), title: "Recess")
        #expect(TodayLessonTimes.morningEnds(classBlocks: [recess, lunch]) == Self.minute(11, 30))
        #expect(TodayLessonTimes.morningEnds(classBlocks: [recess]) == ScheduleDayHalf.noon)
        #expect(TodayLessonTimes.morningEnds(classBlocks: []) == ScheduleDayHalf.noon)
    }

    @Test("The next time with the other class is the first later day with a turn in their room")
    func nextOtherClassTime() throws {
        let wednesday = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 16)))
        let thursday = try #require(calendar.date(byAdding: .day, value: 1, to: wednesday))
        var wed = UpNextTimingDay(day: wednesday, start: 525, cleanUp: 915)
        wed.lessonWindows = [UpNextBusy(start: Self.minute(10, 15), end: Self.minute(10, 45), title: "Adolescents")]
        var thu = UpNextTimingDay(day: thursday, start: 525, cleanUp: 915)
        thu.lessonWindows = [UpNextBusy(start: Self.minute(10, 15), end: Self.minute(10, 45), title: "Adolescents")]
        let next = TodayLessonTimes.nextOtherClassTime(after: wednesday, in: [wed, thu], calendar: calendar)
        #expect(next?.day == thursday)
        #expect(next?.minute == Self.minute(10, 15))
    }

    // MARK: - The time column

    @Test("An untimed lesson shows its estimate, or No room today, else its half; a passed one its half")
    func column() {
        let estimate = TodayLessonTimes.column(
            estimate: Self.minute(14, 10), noRoom: false, isPassed: false, pickHalf: .afternoon
        )
        #expect(estimate?.text == "~2:10")
        #expect(TodayLessonTimes.column(estimate: nil, noRoom: true, isPassed: false, pickHalf: .afternoon)?
            .text == "No room today")
        #expect(TodayLessonTimes.column(estimate: nil, noRoom: false, isPassed: false, pickHalf: .afternoon)?
            .text == "PM")
        let passed = TodayLessonTimes.column(
            estimate: Self.minute(13, 40), noRoom: false, isPassed: true, pickHalf: .morning
        )
        #expect(passed?.text == "AM")
        #expect(TodayLessonTimes.column(estimate: nil, noRoom: false, isPassed: false, pickHalf: nil) == nil)
    }

    @Test("Pushed off for want of time is No room; pushed off for a child or the other class isn't")
    func noRoomReasons() {
        #expect(TodayMeetingTimes.isNoRoom(nil))
        #expect(TodayMeetingTimes.isNoRoom(.noRoom))
        #expect(TodayMeetingTimes.isNoRoom(.steppedPast("Lunch")))
        #expect(!TodayMeetingTimes.isNoRoom(.absent(["A"])))
        #expect(!TodayMeetingTimes.isNoRoom(.twiceInHalf(["A"], .afternoon)))
        #expect(!TodayMeetingTimes.isNoRoom(.waitsForOtherClassTime("With the adolescents")))
    }

    // MARK: - Given lessons take no time

    private func at(_ hour: Int, _ minute: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: hour, minute: minute)))
    }

    private func days() throws -> [UpNextTimingDay] {
        let wednesday = calendar.startOfDay(for: try at(0, 0))
        let thursday = try #require(calendar.date(byAdding: .day, value: 1, to: wednesday))
        return [wednesday, thursday].map { day in
            var timing = UpNextTimingDay(day: day, start: Self.minute(8, 45), cleanUp: Self.minute(15, 15))
            timing.onePerHalf = false
            return timing
        }
    }

    @Test("A given pick with no time today isn't on the list and holds no slot; one given today sits where it was")
    func givenTakesNoTime() throws {
        let ledger = UpNextLedger.inMemory()
        var givenNoTime = UpNextRunningListBuilder.Pick(
            lessonID: "GIVEN", lessonName: "Checkerboard", children: ["L"], childNames: "Leiba"
        )
        givenNoTime.isGiven = true
        var givenAtOne = UpNextRunningListBuilder.Pick(
            lessonID: "GIVEN2", lessonName: "Webbing", children: ["E"], childNames: "Etty", givenAt: try at(13, 0)
        )
        givenAtOne.isGiven = true
        let open = UpNextRunningListBuilder.Pick(
            lessonID: "OPEN", lessonName: "Nouns", children: ["M"], childNames: "Maya"
        )
        let list = UpNextRunningListBuilder.build(
            picks: [givenNoTime, givenAtOne, open], ledger: ledger, days: try days(), now: try at(13, 30),
            calendar: calendar
        )
        #expect(list.rows.map(\.lessonID) == ["GIVEN2", "OPEN"])
        #expect(list.rows[0].isGiven)
        #expect(list.rows[1].timed.dayIndex == 0)
        #expect(list.rows[1].timed.start == Self.minute(13, 30))
    }

    @Test("Given times are found by lesson and child")
    func givenAtLookup() throws {
        let early = try at(9, 0)
        let late = try at(13, 5)
        let times = ["LESSON|A": early, "LESSON|B": late]
        #expect(UpNextRunningListBuilder.givenAt("lesson", children: ["a", "b"], in: times) == late)
        #expect(UpNextRunningListBuilder.givenAt("other", children: ["a"], in: times) == nil)
    }

    // MARK: - A whole-class lesson in the afternoon

    @Test("A big lesson not for the whole class still moves the children's other afternoon lessons off today")
    func wholeClassTakesTheAfternoon() throws {
        var day = try days()[0]
        day.onePerHalf = true
        var next = try days()[1]
        next.onePerHalf = true
        let wednesday = day.day
        let items = [
            UpNextTimingItem(
                id: "GASSES", children: ["A", "B", "C"], length: 30, plannedDay: wednesday,
                setMinute: Self.minute(14, 45)
            ),
            UpNextTimingItem(id: "NOUNS", children: ["A", "B"], length: 30),
            UpNextTimingItem(id: "LINES", children: ["C"], length: 30)
        ]
        let result = UpNextTiming.schedule(items, days: [day, next], nowMinute: Self.minute(13, 28))
        #expect(result.item("GASSES")?.dayIndex == 0)
        #expect(result.item("NOUNS")?.dayIndex == 1)
        let why = result.item("NOUNS").flatMap { $0.skipped[0] ?? $0.why }
        if case .twiceInHalf = why {} else {
            Issue.record("Expected a second lesson in the half, got \(String(describing: why))")
        }
        // Today's row then says why, not a bare "PM".
        let line = TodayMeetingTimes.movedOffLine(
            why, landsOn: next.day, today: wednesday, names: ["A": "Maya S", "B": "Dalia S"], calendar: calendar
        )
        #expect(line == "Up next moves it to tomorrow: Dalia S and Maya S already have a lesson this afternoon")
        let column = TodayLessonTimes.column(
            estimate: nil, noRoom: false, movedOff: true, isPassed: false, pickHalf: .afternoon
        )
        #expect(column == .notToday)
        // Absent, or waiting for the other class's time: no such line.
        #expect(TodayMeetingTimes.movedOffLine(
            .absent(["A"]), landsOn: next.day, today: wednesday, names: [:], calendar: calendar
        ) == nil)
    }

    @Test("A whole-class lesson takes its time but not a child's lesson in the half: small groups stay today")
    func wholeClassLeavesRoom() throws {
        var day = try days()[0]
        day.onePerHalf = true
        var next = try days()[1]
        next.onePerHalf = true
        let items = [
            UpNextTimingItem(
                id: "GASSES", children: ["A", "B", "C"], length: 30, plannedDay: day.day,
                setMinute: Self.minute(14, 45), isWholeClass: true
            ),
            UpNextTimingItem(id: "NOUNS", children: ["A", "B"], length: 30),
            UpNextTimingItem(id: "LINES", children: ["C"], length: 30)
        ]
        let result = UpNextTiming.schedule(items, days: [day, next], nowMinute: Self.minute(13, 28))
        #expect(result.item("GASSES")?.start == Self.minute(14, 45))
        #expect(result.item("NOUNS")?.dayIndex == 0)
        #expect(result.item("NOUNS")?.start == Self.minute(13, 28))
        #expect(result.item("LINES")?.dayIndex == 0)
        #expect(result.item("LINES")?.start == Self.minute(13, 58))
        // Two small groups for one child in the half still move one on.
        let twice = UpNextTiming.schedule(
            [
                UpNextTimingItem(id: "X", children: ["A"], length: 30),
                UpNextTimingItem(id: "Y", children: ["A"], length: 30)
            ],
            days: [day, next], nowMinute: Self.minute(13, 28)
        )
        #expect(twice.item("Y")?.dayIndex == 1)
    }

    @Test("A lesson with every child of the class is whole-class; the day check doubles nobody up with it")
    func wholeClassInDayCheck() {
        #expect(UpNextRunningListBuilder.isWholeClass(["a", "b", "c", "z"], line: ["A", "B", "C"]))
        #expect(!UpNextRunningListBuilder.isWholeClass(["A", "B"], line: ["A", "B", "C"]))
        #expect(!UpNextRunningListBuilder.isWholeClass(["A"], line: []))
        var gasses = UpNextDayCheck.Lesson(
            name: "Gasses", children: ["A", "B"], start: Self.minute(14), half: .afternoon
        )
        gasses.isWholeClass = true
        let nouns = UpNextDayCheck.Lesson(name: "Nouns", children: ["A", "B"], start: nil, half: .afternoon)
        #expect(UpNextDayCheck.lines(lessons: [gasses, nouns], notFitting: 0, away: .empty) { $0 }.isEmpty)
    }

    // MARK: - Overdue meetings

    @Test("An overdue child's pinned time that passed unmet is held again from now; lessons plan around it")
    func passedOverduePin() {
        var day = UpNextTimingDay(day: Date(timeIntervalSince1970: 1_797_000_000), start: 525, cleanUp: 915)
        day.classBlocks = [UpNextBusy(start: Self.minute(11, 30), end: Self.minute(12, 30), title: "Lunch")]
        let requests = [
            MeetingRequest(id: "ORA", children: ["O"], setMinute: Self.minute(8, 45), holdsTime: true, overdueBy: 54),
            MeetingRequest(id: "PIN", children: ["P"], setMinute: Self.minute(9))
        ]
        let now = Self.minute(13, 21)
        let holds = MeetingPlacement.holds(requests, day: day, from: now)
        #expect(holds.first { $0.id == "ORA" }?.start == now)
        #expect(holds.first { $0.id == "ORA" }?.how == .held)
        // A meeting that isn't overdue keeps its passed pin.
        #expect(holds.first { $0.id == "PIN" }?.start == Self.minute(9))
        let timed = MeetingPlacement.applying(holds, of: requests, to: day)
        let placed = MeetingPlacement.place(requests, day: timed, lessons: [], from: now)
        #expect(placed.first { $0.id == "ORA" }?.start == now)
        #expect(placed.first { $0.id == "ORA" }?.how == .held)
        // Lessons step past it.
        let lessons = UpNextTiming.schedule(
            [UpNextTimingItem(id: "L", children: ["X"], length: 30)], days: [timed], nowMinute: now
        )
        #expect(lessons.item("L")?.start == now + MeetingPlacement.length)
    }

    @Test("A released pin still counts toward the three overdue meetings a day")
    func releasedPinCounts() {
        let day = UpNextTimingDay(day: Date(timeIntervalSince1970: 1_797_000_000), start: 525, cleanUp: 915)
        let requests = (1...3).map {
            MeetingRequest(id: "H\($0)", children: ["C\($0)"], holdsTime: true, overdueBy: 10)
        } + [MeetingRequest(id: "PASSED", children: ["P"], setMinute: 525, holdsTime: true, overdueBy: 5)]
        let holds = MeetingPlacement.holds(requests, day: day, from: Self.minute(13))
        // The least overdue of four takes no held time.
        #expect(holds.contains { $0.id == "PASSED" } == false)
    }

    // MARK: - One line for a whole-class clash

    @Test("Many children with one shared lesson twice in a half: one line, the rest named")
    func sharedClash() {
        let children = (1...5).map { "C\($0)" }
        let lessons = [
            UpNextDayCheck.Lesson(name: "Gasses", children: children + ["D"], start: Self.minute(14), half: .afternoon),
            UpNextDayCheck.Lesson(name: "Nouns", children: children, start: nil, half: .afternoon),
            UpNextDayCheck.Lesson(name: "Lines", children: ["D"], start: nil, half: .afternoon)
        ]
        let lines = UpNextDayCheck.lines(lessons: lessons, notFitting: 0, away: .empty) { $0 }
        #expect(lines == ["6 children have Gasses and another lesson in the afternoon."])
        // Two children: still named one by one.
        let two = UpNextDayCheck.lines(
            lessons: [
                UpNextDayCheck.Lesson(name: "Gasses", children: ["A", "B"], start: nil, half: .afternoon),
                UpNextDayCheck.Lesson(name: "Nouns", children: ["A", "B"], start: nil, half: .afternoon)
            ],
            notFitting: 0, away: .empty
        ) { $0 }
        #expect(two.count == 2)
    }

    // MARK: - Nothing starts at clean-up (Danny, 2026-12-16: "3:15 is too late")

    @Test("A set time at clean-up has no room that day: it goes to the next, its time untouched")
    func setTimeAtCleanUp() throws {
        let day = try days()[0]
        let next = try days()[1]
        let items = [
            UpNextTimingItem(
                id: "GASSES", children: ["A", "B"], length: 30, plannedDay: day.day, setMinute: Self.minute(15, 15)
            ),
            UpNextTimingItem(
                id: "LINES", children: ["C"], length: 30, plannedDay: day.day, setMinute: Self.minute(15, 10)
            )
        ]
        let result = UpNextTiming.schedule(items, days: [day, next], nowMinute: Self.minute(13, 28))
        let gasses = try #require(result.item("GASSES"))
        #expect(gasses.dayIndex == 1)
        #expect(gasses.skipped[0] == .noRoom)
        #expect(gasses.why == .noRoom)
        #expect(TodayMeetingTimes.isNoRoom(gasses.skipped[0]))
        #expect(result.item("LINES")?.dayIndex == 0, "3:10 is before clean-up")
        #expect(result.item("LINES")?.start == Self.minute(15, 10))
    }

    @Test("An open lesson never starts at clean-up: one that would goes to the next day")
    func openLessonStopsBeforeCleanUp() throws {
        let day = try days()[0]
        let next = try days()[1]
        let items = [UpNextTimingItem(id: "NOUNS", children: ["A"], length: 30)]
        let atCleanUp = UpNextTiming.schedule(items, days: [day, next], nowMinute: Self.minute(15, 15))
        #expect(atCleanUp.item("NOUNS")?.dayIndex == 1)
        let before = UpNextTiming.schedule(items, days: [day, next], nowMinute: Self.minute(15, 10))
        #expect(before.item("NOUNS")?.dayIndex == 0)
        #expect(before.item("NOUNS")?.start == Self.minute(15, 10))
    }

    @Test("The time picker offers only times before clean-up")
    func pickerStopsBeforeCleanUp() {
        let standard = LessonTimeChoices.beforeCleanUp(
            LessonTimeChoices.afternoon, cleanUp: UpNextLedger.DayTimes.standard.cleanUp
        )
        #expect(standard.last == Self.minute(15))
        #expect(!standard.contains(Self.minute(15, 15)))
        #expect(LessonTimeChoices.beforeCleanUp(LessonTimeChoices.afternoon, cleanUp: Self.minute(14, 30)).last
            == Self.minute(14, 15))
        let picker = LessonTimePicker(lessonTitle: "Gasses", current: nil, cleanUp: Self.minute(15, 15),
                                      set: { _, _ in }, remove: {})
        #expect(picker.latestStart == LessonClockTime(hour: 15, minute: 10))
    }
}

