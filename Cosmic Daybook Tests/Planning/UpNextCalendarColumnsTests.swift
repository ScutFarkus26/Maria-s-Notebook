import Foundation
import Testing
@testable import CosmicDaybook

/// Plan "Up next as day columns": what one day column shows, the day's
/// fullness tag, the class's blocks folded into lines, and the Away lane.
@Suite("Up next calendar: day columns")
@MainActor
struct UpNextCalendarColumnsTests {

    private let calendar = AppCalendar.shared

    private func day(_ dayOfMonth: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: dayOfMonth)))
    }

    /// 8:45 to 3:15, lunch, recess and quiet time from 11:30 to 1:30.
    private func timingDay() throws -> UpNextTimingDay {
        UpNextTimingDay(day: try day(21), start: 525, cleanUp: 915, classBlocks: [
            UpNextBusy(start: 690, end: 750, title: "Lunch"), UpNextBusy(start: 750, end: 780, title: "Recess"),
            UpNextBusy(start: 780, end: 810, title: "Quiet time")
        ])
    }

    // MARK: - Fullness

    @Test("A day whose lessons take all the free time is full")
    func full() {
        #expect(UpNextDayFullness.of(lessonMinutes: 270, freeMinutes: 270) == .full)
        #expect(UpNextDayFullness.of(lessonMinutes: 300, freeMinutes: 270) == .full)
        #expect(UpNextDayFullness.of(lessonMinutes: 300, freeMinutes: 270).words == "Day is full")
        #expect(UpNextDayFullness.fill(lessonMinutes: 300, freeMinutes: 270) == 1)
    }

    @Test("Under half an hour left says how many minutes")
    func almostFull() {
        let tag = UpNextDayFullness.of(lessonMinutes: 255, freeMinutes: 270)
        #expect(tag == .almostFull(minutesLeft: 15))
        #expect(tag.words == "15 min left")
        #expect(UpNextDayFullness.of(lessonMinutes: 241, freeMinutes: 270).words == "29 min left")
    }

    @Test("Half an hour or more left says how much is free, in hours and minutes")
    func free() {
        #expect(UpNextDayFullness.of(lessonMinutes: 240, freeMinutes: 270) == .free(minutes: 30))
        #expect(UpNextDayFullness.of(lessonMinutes: 240, freeMinutes: 270).words == "30 min free")
        #expect(UpNextDayFullness.of(lessonMinutes: 195, freeMinutes: 270).words == "1 hr 15 free")
        #expect(UpNextDayFullness.of(lessonMinutes: 150, freeMinutes: 270).words == "2 hr free")
        #expect(UpNextDayFullness.fill(lessonMinutes: 135, freeMinutes: 270) == 0.5)
    }

    @Test("A day done for the day says so, whatever its lessons")
    func done() {
        #expect(UpNextDayFullness.of(lessonMinutes: 0, freeMinutes: 270, isDone: true) == .done)
        #expect(UpNextDayFullness.of(lessonMinutes: 0, freeMinutes: 270, isDone: true).words == "Done for the Day")
    }

    @Test("Free time is the start to clean-up less the class's blocks, each minute once")
    func freeMinutes() throws {
        var day = try timingDay()
        #expect(UpNextCalendarColumns.freeMinutes(on: day) == 390 - 120)
        // Overlapping blocks count once; one running past clean-up counts to it.
        day.classBlocks += [
            UpNextBusy(start: 700, end: 720, title: "Lunch helpers"),
            UpNextBusy(start: 900, end: 960, title: "Dismissal")
        ]
        #expect(UpNextCalendarColumns.freeMinutes(on: day) == 390 - 120 - 15)
        let tag = UpNextCalendarColumns.fullness(
            on: try timingDay(), lessons: [(start: 540, end: 570), (start: 570, end: 600)], isDone: false
        )
        #expect(tag.tag == .free(minutes: 210))
        #expect(tag.tag.words == "3 hr 30 free")
    }

    // MARK: - Folding

    @Test("Blocks that touch fold into one line, in time order")
    func foldTouching() {
        let folded = UpNextCalendarColumns.fold([
            UpNextBusy(start: 780, end: 810, title: "Quiet time"),
            UpNextBusy(start: 690, end: 750, title: "Lunch"),
            UpNextBusy(start: 750, end: 780, title: "recess")
        ])
        #expect(folded.count == 1)
        #expect(folded.first?.start == 690)
        #expect(folded.first?.end == 810)
        #expect(folded.first?.title == "Lunch · Recess · Quiet time")
    }

    @Test("A gap between blocks starts a new line; overlapping ones fold")
    func foldGap() {
        let folded = UpNextCalendarColumns.fold([
            UpNextBusy(start: 660, end: 690, title: "Yoga"),
            UpNextBusy(start: 690, end: 750, title: "Lunch"),
            UpNextBusy(start: 700, end: 740, title: "Lunch"),
            UpNextBusy(start: 900, end: 930, title: "Tae-Kwon-Do")
        ])
        #expect(folded.map(\.title) == ["Yoga · Lunch", "Tae-Kwon-Do"])
        #expect(folded.map(\.start) == [660, 900])
        #expect(folded.map(\.end) == [750, 930])
    }

    @Test("The column folds the class's blocks and the guide's turns, never a meeting")
    func columnBlocks() throws {
        var day = try timingDay()
        day.guideBusy = [
            UpNextBusy(start: 810, end: 840, title: "Library"),
            UpNextBusy(start: 600, end: 610, title: "Meeting with Maya S", meetingID: "M1")
        ]
        #expect(UpNextCalendarColumns.blocks(on: day).map(\.title) == ["Lunch · Recess · Quiet time · Library"])
    }

    // MARK: - Away

    @Test("Away lists children with other teachers and events, not the guide's own time with a group")
    func away() throws {
        var day = try timingDay()
        day.lessonWindows = [UpNextBusy(start: 615, end: 660, title: "Adolescent room", children: ["T1", "T2"])]
        day.otherClassChildren = ["T3"]
        day.childrenBusy = [
            // The guide's own time with the adolescents, listed on their lane too.
            UpNextBusy(start: 615, end: 660, title: "Adolescent math", children: ["T1", "T3"]),
            UpNextBusy(start: 540, end: 565, title: "Kodesh group", children: ["A", "B"]),
            UpNextBusy(start: 555, end: 585, title: "Book Club: A Little Princess", children: ["C"]),
            // Overlaps his window but takes a child of his own class: she is away.
            UpNextBusy(start: 630, end: 660, title: "Speech", children: ["T1", "D"]),
            UpNextBusy(start: 0, end: ScheduleDayHalf.noon, title: "not available", children: ["E"]),
            UpNextBusy(start: 840, end: 1440, title: "leaving early", children: ["F"])
        ]
        let away = UpNextCalendarColumns.away(on: day)
        #expect(away.map(\.title) == ["Kodesh group", "Book Club: A Little Princess", "Speech", "leaving early"])
        // Leaving early is drawn to clean-up.
        #expect(away.last?.end == 915)
        #expect(away.allSatisfy { $0.title != "Adolescent math" })
    }

    @Test("A day with nobody away has an empty lane")
    func nobodyAway() throws {
        #expect(UpNextCalendarColumns.away(on: try timingDay()).isEmpty)
    }

    // MARK: - Words

    @Test("Meetings read as one line of names")
    func meetingWords() {
        #expect(UpNextCalendarWords.meetings([]) == nil)
        #expect(UpNextCalendarWords.meetings(["Sarah M"]) == "Meeting: Sarah M")
        #expect(UpNextCalendarWords.meetings(["Sarah M", "Sarah Z"]) == "Meetings: Sarah M, Sarah Z")
        #expect(UpNextCalendarWords.notGiven(3, movedTo: "Monday") == "3 not given → moved to Monday")
    }

    // MARK: - Done for the Day

    @Test("Done for the Day's mark keeps the lessons it moved, and comes off again")
    func dayDoneMark() throws {
        let ledger = UpNextLedger.inMemory()
        let today = try day(18)
        let token = UpNextToken(planID: "P1", lessonID: "L1", children: ["A"])
        #expect(!ledger.dayDone(on: today))
        ledger.setDayDone(true, on: today, moved: [token], today: today)
        #expect(ledger.dayDone(on: today))
        #expect(ledger.daysDone[today] == [token])
        ledger.setDayDone(false, on: today, today: today)
        #expect(!ledger.dayDone(on: today))
        #expect(ledger.daysDone.isEmpty)
    }

    @Test("Once today is done, nothing more is timed on it and the column shows it done")
    func doneDayTimesNothing() throws {
        let ledger = UpNextLedger.inMemory()
        let today = try day(18)
        let days = [
            UpNextTimingDay(day: today, start: 525, cleanUp: 915),
            UpNextTimingDay(day: try day(21), start: 525, cleanUp: 915)
        ]
        let now = try #require(calendar.date(byAdding: .minute, value: 600, to: today))
        let pick = UpNextRunningListBuilder.Pick(
            lessonID: "L1", lessonName: "Checkerboard", children: ["A"], childNames: "Maya S", subject: .math
        )
        let open = UpNextRunningListBuilder.build(
            picks: [pick], ledger: ledger, days: days, now: now, calendar: calendar
        )
        #expect(open.rows.first?.timed.dayIndex == 0)
        #expect(open.rows.first?.subject == .math)

        let moved = UpNextToken(planID: nil, lessonID: "L1", children: ["A"])
        ledger.setDayDone(true, on: today, moved: [moved], today: today)
        let list = UpNextRunningListBuilder.build(
            picks: [pick], ledger: ledger, days: days, now: now, calendar: calendar
        )
        #expect(list.rows.first?.timed.dayIndex == 1)
        #expect(list.doneDays[today] == [moved])
        let column = UpNextCalendarDay(list: list, index: 0, today: now)
        #expect(column.isDone)
        #expect(column.fullness == .done)
        #expect(column.moved.map(\.lessonName) == ["Checkerboard"])
        #expect(column.movedLine == "1 not given → moved to Monday")
    }

    @Test("The column puts lessons and folded blocks in time order, with the day's meetings")
    func columnEntries() throws {
        let ledger = UpNextLedger.inMemory()
        let monday = try day(21)
        let days = [try timingDay()]
        let picks = ["L1", "L2", "L3", "L4", "L5", "L6", "L7"].map {
            UpNextRunningListBuilder.Pick(lessonID: $0, lessonName: $0, children: [$0], childNames: $0)
        }
        let now = try #require(calendar.date(byAdding: .minute, value: 480, to: monday))
        var list = UpNextRunningListBuilder.build(
            picks: picks, ledger: ledger, days: days, now: now, calendar: calendar
        )
        list.meetings = [monday: ["S1", "S2"]]
        list.names = ["S1": "Sarah M", "S2": "Sarah Z"]
        let column = UpNextCalendarDay(list: list, index: 0, today: now)
        #expect(column.meetingLine == "Meetings: Sarah M, Sarah Z")
        let starts = column.entries.map { entry -> Int in
            switch entry {
            case .lesson(let row, _): row.timed.start
            case .block(let block): block.start
            }
        }
        #expect(starts == starts.sorted())
        #expect(column.entries.contains(.block(UpNextFoldedBlock(
            start: 690, end: 810, titles: ["Lunch", "Recess", "Quiet time"]
        ))))
        #expect(column.count == "7 lessons")
    }
}
