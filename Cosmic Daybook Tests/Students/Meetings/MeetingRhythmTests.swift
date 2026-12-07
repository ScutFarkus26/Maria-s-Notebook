import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

// The meeting rhythm (plan "Meeting rhythm and work chart", Part 1): the
// choice and its stored value, who counts as new, when she is due, the order
// Today names the due children in, the words, the queue's per-child rhythm,
// and the writes (Edit form, Claude's update_student) and reads
// (student_record, Today).
@Suite("Meeting rhythm")
struct MeetingRhythmTests {
    private let calendar = AppCalendar.shared

    private func day(_ dayOfMonth: Int, month: Int = 11, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: dayOfMonth, hour: 10))!
    }

    // MARK: - The choice

    @Test("Each choice stores nil (default), 0 (Off) or school days, and reads back")
    func choiceRoundTrips() {
        for choice in MeetingRhythmChoice.allCases {
            #expect(MeetingRhythmChoice(storedDays: choice.storedDays) == choice)
        }
        #expect(MeetingRhythmChoice.standard.storedDays == nil)
        #expect(MeetingRhythmChoice.off.storedDays == 0)
        #expect(MeetingRhythmChoice.weeks(3).storedDays == 15)
        // A value set elsewhere rounds to the nearest whole week, 1–4.
        #expect(MeetingRhythmChoice(storedDays: 7) == .weeks(1))
        #expect(MeetingRhythmChoice(storedDays: 8) == .weeks(2))
        #expect(MeetingRhythmChoice(storedDays: 60) == .weeks(4))
        #expect(MeetingRhythmChoice(storedDays: -3) == .off)
    }

    @Test("New: within 6 weeks of the later of her start and her last level change")
    func newChild() {
        #expect(MeetingRhythm.isNew(started: day(1), levelChanged: nil, now: day(20)))
        // 42 calendar days on, she isn't new any more.
        #expect(!MeetingRhythm.isNew(started: day(1, month: 10), levelChanged: nil, now: day(12)))
        #expect(MeetingRhythm.isNew(started: day(1, month: 10), levelChanged: nil, now: day(11)))
        // A recent promotion makes her new again.
        #expect(MeetingRhythm.isNew(started: day(1, year: 2024), levelChanged: day(10), now: day(20)))
        // No dates, or a start still ahead: not new.
        #expect(!MeetingRhythm.isNew(started: nil, levelChanged: nil, now: day(20)))
        #expect(!MeetingRhythm.isNew(started: day(25), levelChanged: nil, now: day(20)))
    }

    @Test("Her rhythm in school days: default 10, 5 while new; weeks × 5; Off is none")
    func rhythmDays() {
        #expect(MeetingRhythm.days(for: .standard, isNew: false) == 10)
        #expect(MeetingRhythm.days(for: .standard, isNew: true) == 5)
        #expect(MeetingRhythm.days(for: .weeks(1), isNew: false) == 5)
        #expect(MeetingRhythm.days(for: .weeks(4), isNew: true) == 20)
        #expect(MeetingRhythm.days(for: .off, isNew: false) == nil)
    }

    // MARK: - Due

    @Test("Due: never met this year, or her rhythm's school days have gone by; never when Off")
    func due() {
        let firstDay = day(1, month: 9)
        #expect(MeetingRhythm.isDue(lastHeld: nil, schoolDaysSince: nil, rhythmDays: 10, epoch: firstDay))
        #expect(!MeetingRhythm.isDue(lastHeld: day(2), schoolDaysSince: 9, rhythmDays: 10, epoch: firstDay))
        #expect(MeetingRhythm.isDue(lastHeld: day(2), schoolDaysSince: 10, rhythmDays: 10, epoch: firstDay))
        #expect(!MeetingRhythm.isDue(lastHeld: nil, schoolDaysSince: nil, rhythmDays: nil, epoch: firstDay))
        // Last year's meeting doesn't count, whatever the count reads.
        let june = day(10, month: 6)
        #expect(MeetingRhythm.isDue(lastHeld: june, schoolDaysSince: 1, rhythmDays: 10, epoch: firstDay))
    }

    @Test("A meeting before the school year reads as never met this year")
    func lastYearsMeeting() {
        let status = MeetingRhythm.status(
            lastHeld: day(10, month: 6), schoolDaysSince: 1, choice: .standard, isNew: false,
            epoch: day(1, month: 9)
        )
        #expect(status.isDue)
        #expect(status.isNeverMetThisYear)
        #expect(status.schoolDaysSince == nil)
        #expect(MeetingRhythmText.met(status) == "Never met this year")
    }

    @Test("Most overdue first, never met before all, the absent left out, ties in roster order")
    func mostOverdueOrder() {
        let ids = (0..<6).map { _ in UUID() }
        func status(_ since: Int?, rhythm: Int? = 10) -> MeetingRhythmStatus {
            MeetingRhythm.status(
                lastHeld: since == nil ? nil : day(2), schoolDaysSince: since,
                choice: rhythm == nil ? .off : .standard, isNew: false, epoch: nil
            )
        }
        let statuses: [UUID: MeetingRhythmStatus] = [
            ids[0]: status(12),         // 2 over
            ids[1]: status(nil),        // never met
            ids[2]: status(20),         // 10 over, but absent
            ids[3]: status(15),         // 5 over
            ids[4]: status(3),          // not due
            ids[5]: status(nil, rhythm: nil) // off
        ]
        let due = MeetingRhythm.mostOverdue(ids, statuses: statuses, excluding: [ids[2]])
        #expect(due == [ids[1], ids[3], ids[0]])
        #expect(MeetingRhythm.mostOverdue(ids, statuses: statuses, limit: 2) == [ids[1], ids[2]])
        let tied = [ids[3], ids[0]]
        let same: [UUID: MeetingRhythmStatus] = [ids[3]: status(nil), ids[0]: status(nil)]
        #expect(MeetingRhythm.mostOverdue(tied, statuses: same) == tied)
    }

    // MARK: - Words

    @Test("Words: weeks when whole, school days when not; the met line and the roster cell")
    func words() {
        #expect(MeetingRhythm.words(schoolDays: 5) == "Every week")
        #expect(MeetingRhythm.words(schoolDays: 10, capitalized: false) == "every 2 weeks")
        #expect(MeetingRhythm.words(schoolDays: 7) == "Every 7 school days")
        #expect(MeetingRhythm.defaultTitle(isNew: false) == "Default (every 2 weeks)")
        #expect(MeetingRhythm.defaultTitle(isNew: true) == "Default (every week while she's new)")
        #expect(MeetingRhythm.summary(choice: .off, isNew: true) == "Off")

        let met = MeetingRhythm.status(
            lastHeld: day(2), schoolDaysSince: 12, choice: .standard, isNew: false, epoch: nil
        )
        #expect(MeetingRhythmText.met(met) == "Met 12 school days ago")
        #expect(MeetingRhythmText.cell(met) == "12 school days ago")
        #expect(MeetingRhythmText.spoken(met) == "Met 12 school days ago, due for a meeting")
        #expect(MeetingRhythmText.dueLine(met) == "12 school days ago · every 2 weeks")
        let off = MeetingRhythm.status(lastHeld: nil, schoolDaysSince: nil, choice: .off, isNew: false, epoch: nil)
        #expect(MeetingRhythmText.met(off) == "Meetings off")
        #expect(!off.isDue)
    }

    // MARK: - The queue

    @Test("The queue uses each child's rhythm; Off counts as met")
    func queueUsesEachRhythm() {
        let weekly = UUID(), fortnightly = UUID(), off = UUID()
        let waited = MeetingQueueSignals(lastMet: day(9), schoolDaysWaiting: 6)
        let result = MeetingQueueArrangement.arrange(
            ids: [weekly, fortnightly, off],
            signals: [weekly: waited, fortnightly: waited, off: MeetingQueueSignals()],
            rules: MeetingQueueRules(cadenceDays: 10, rhythms: [weekly: 5, off: 0]),
            now: day(17), calendar: calendar, epoch: nil
        )
        #expect(result.upNext == [weekly])
        #expect(Set(result.met) == [fortnightly, off])
    }

    // MARK: - Writes and reads

    @Test("The Edit form's write stores the rhythm and stamps the record; set() says when it changed")
    @MainActor
    func repositoryWrite() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let child = CoreDataTestHelpers.seedStudent(in: context, firstName: "Maya", lastName: "Soto", level: .upper)
        child.modifiedAt = day(1)
        #expect(CoreDataTestHelpers.save(context))
        let id = try #require(child.id)

        #expect(StudentRepository(context: context).updateStudent(id: id, meetingRhythm: .weeks(3)))
        #expect(child.meetingRhythmDays?.intValue == 15)
        #expect((child.modifiedAt ?? .distantPast) > day(1))
        #expect(MeetingRhythm.choice(for: child) == .weeks(3))

        #expect(!MeetingRhythm.set(.weeks(3), on: child))
        #expect(MeetingRhythm.set(.standard, on: child))
        #expect(child.meetingRhythmDays == nil)
    }

    @Test("Today names the due children: never met, not absent, not booked, not Off, at most three")
    @MainActor
    func todayDueLine() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let names = ["Ada", "Bea", "Cleo", "Dina", "Eva", "Fay"]
        let kids = names.map {
            CoreDataTestHelpers.seedStudent(in: context, firstName: $0, lastName: "Lee", level: .upper)
        }
        kids[1].meetingRhythmDays = 0 // Bea: Off
        // Cleo met today.
        let held = CDStudentMeeting(context: context)
        held.studentID = try #require(kids[2].id).uuidString
        held.date = Date()
        held.completed = true
        #expect(CoreDataTestHelpers.save(context))

        let due = TodayMeetingsDue.children(
            roster: kids, levelFilter: .all, excluding: [try #require(kids[0].id)], context: context
        )
        #expect(due.map(\.name) == ["Dina L", "Eva L", "Fay L"])
        #expect(due.first?.detail == "Not met yet this year")
    }

    @Test("Claude: update_student sets the rhythm; student_record reports it, the last meeting and due")
    @MainActor
    func overMCP() async throws {
        let context = try CoreDataTestHelpers.makeContext()
        let tools = MCPNotebookTools.makeTools(context: { context })
        let update = try #require(tools.first { $0.name == "update_student" })
        let record = try #require(tools.first { $0.name == "student_record" })
        let maya = CoreDataTestHelpers.seedStudent(in: context, firstName: "Maya", lastName: "Soto", level: .upper)
        #expect(CoreDataTestHelpers.save(context))

        let profile = try await record.handler(["student_name": "Maya", "sections": ["profile"]])
        #expect(profile.contains("Meetings: every 2 weeks (the default); no meeting held yet; due for a meeting."))

        let reply = try await update.handler(["student": "Maya", "meeting_rhythm": "3_weeks"])
        #expect(reply.contains("meetings → every 3 weeks"))
        #expect(maya.meetingRhythmDays?.intValue == 15)

        let held = CDStudentMeeting(context: context)
        held.studentID = try #require(maya.id).uuidString
        held.date = Date()
        held.completed = true
        #expect(CoreDataTestHelpers.save(context))
        let meetings = try await record.handler(["student_name": "Maya", "sections": ["meetings"]])
        #expect(meetings.contains("Meetings: every 3 weeks; last held"))
        #expect(meetings.contains("today; not due."))

        _ = try await update.handler(["student": "Maya", "meeting_rhythm": "off"])
        let off = try await record.handler(["student_name": "Maya", "sections": ["profile"]])
        #expect(off.contains("Meetings: off (she is never due)."))
        await #expect(throws: (any Error).self) {
            _ = try await update.handler(["student": "Maya", "meeting_rhythm": "5 weeks"])
        }
        #expect(try MCPNotebookTools.meetingRhythmChoice("2 weeks") == .weeks(2))
        #expect(try MCPNotebookTools.meetingRhythmChoice("1_week") == .weeks(1))
    }
}
