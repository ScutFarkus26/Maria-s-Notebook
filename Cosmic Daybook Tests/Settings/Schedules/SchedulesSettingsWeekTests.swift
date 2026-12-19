import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Settings › Schedules' week (2026-12-19): each day's lesson time left
/// (lessons start to clean-up, less our class's blocks), and how each block
/// is drawn.
@Suite("Settings › Schedules: the week")
@MainActor
struct SchedulesSettingsWeekTests {
    private typealias Support = TimetableTestSupport

    private static let day = UpNextLedger.DayTimes(start: 8 * 60 + 45, cleanUp: 15 * 60 + 15)

    // MARK: - Free time, plain

    @Test("Nothing blocked leaves lessons start to clean-up free")
    func nothingBlocked() {
        #expect(SchedulesSettingsWeek.freeMinutes(start: 525, cleanUp: 915, busy: []) == 390)
    }

    @Test("Blocks that overlap count once, and only their part inside the day")
    func overlapsAndEdges() {
        let busy = [
            690..<750,      // Lunch 11:30–12:30
            720..<780,      // Recess 12:00–1:00, half under lunch
            480..<555,      // 8:00–9:15: only 8:45–9:15 is in the day
            900..<960,      // 3:00–4:00: only 3:00–3:15 is in the day
            960..<1020      // 4:00–5:00: after clean-up, no lesson time lost
        ]
        // 390 minutes, less 90 (11:30–1:00), 30 (8:45–9:15) and 15 (3:00–3:15).
        #expect(SchedulesSettingsWeek.freeMinutes(start: 525, cleanUp: 915, busy: busy) == 255)
    }

    @Test("A block over the whole day leaves no lesson time; a start after clean-up leaves none either")
    func wholeDay() {
        #expect(SchedulesSettingsWeek.freeMinutes(start: 525, cleanUp: 915, busy: [525..<915]) == 0)
        #expect(SchedulesSettingsWeek.freeMinutes(start: 915, cleanUp: 525, busy: []) == 0)
    }

    @Test("Free time in plain words")
    func freeText() {
        #expect(SchedulesSettingsWeek.freeText(210) == "3 hr 30 free")
        #expect(SchedulesSettingsWeek.freeText(240) == "4 hr free")
        #expect(SchedulesSettingsWeek.freeText(45) == "45 min free")
        #expect(SchedulesSettingsWeek.freeText(0) == "No lesson time")
    }

    // MARK: - Free time on a day

    @Test("A day's free time counts our class's blocks and one-day blocks, not other teachers' groups")
    func resolvedDay() throws {
        let tuesday = Support.tuesday
        let blocks = [
            Support.block(Support.ourClass, .tuesday, 690, 60, "Lunch"),
            Support.block(Support.ourClass, .tuesday, 750, 30, "Recess"),
            Support.block(Support.ourClass, .tuesday, 780, 30, "Quiet time"),
            // A group: the children leave, the class keeps its lesson time.
            Support.block(Support.devora, .tuesday, 540, 30, "Book Club", children: [Support.lucy]),
            // An assembly on this Tuesday only.
            Support.block(Support.ourClass, oneOff: tuesday, 810, 45, "Assembly")
        ]
        let resolved = Support.resolve(tuesday, blocks: blocks)
        // 390 − 120 (lunch, recess, quiet time) − 45 (assembly).
        #expect(SchedulesSettingsWeek.freeMinutes(resolved, times: Self.day) == 225)
        // The same day starting late (a one-day time change): 30 minutes less.
        let late = UpNextLedger.DayTimes(start: 9 * 60 + 15, cleanUp: 15 * 60 + 15)
        #expect(SchedulesSettingsWeek.freeMinutes(resolved, times: late) == 195)
    }

    @Test("A day with no school has no free time to show")
    func noSchool() {
        let resolved = Support.resolve(Support.wednesday, blocks: [], isSchoolDay: false)
        #expect(SchedulesSettingsWeek.freeMinutes(resolved, times: Self.day) == nil)
    }

    // MARK: - How blocks are drawn

    @Test("Our class's blocks, other teachers' groups and one-day blocks each read as their kind, in time order")
    func entryKinds() {
        let tuesday = Support.tuesday
        let blocks = [
            Support.block(Support.ourClass, .tuesday, 690, 60, "Lunch"),
            Support.block(Support.devora, .tuesday, 540, 30, "Book Club", children: [Support.lucy]),
            Support.block(Support.ourClass, oneOff: tuesday, 810, 45, "Assembly")
        ]
        let entries = SchedulesSettingsWeek.entries(
            Support.resolve(tuesday, blocks: blocks), names: [Support.lucy.uppercased(): "Lucy B"]
        )
        #expect(entries.map(\.title) == ["Book Club", "Lunch", "Assembly"])
        #expect(entries.map(\.kind) == [.group(laneID: Support.devora.id), .classBlock, .oneDay])
        #expect(entries[0].who == "Morah Devora · Lucy B")
        #expect(entries[1].who.isEmpty)
        #expect(entries[2].timeText == "1:30–2:15")
    }

    @Test("A weekly block changed for one date only reads as a one-day block on that date")
    func changedForOneDay() throws {
        let context = try Support.context()
        let (model, lanes) = try SchedulesPageTestSupport.setUpPage(context)
        let ourClass = try #require(lanes.first { $0.name == "Our class" })
        #expect(model.addBlock(
            TimetableBlockValues(startMinute: 690, lengthMinutes: 60, title: "Lunch"), laneID: ourClass.id,
            on: [.monday, .tuesday]
        ))
        let before = Support.resolveStored(Support.tuesday, in: context)
        let lunchID = try #require(before.lane(ourClass.id)?.items.first?.block?.id)
        var edit = TimetableService.BlockEdit()
        edit.startMinute = 720
        #expect(model.edit(blockID: lunchID, applying: edit, scope: .onlyThisDay, on: Support.tuesday))

        let tuesday = SchedulesSettingsWeek.entries(Support.resolveStored(Support.tuesday, in: context), names: [:])
        let monday = SchedulesSettingsWeek.entries(Support.resolveStored(Support.monday, in: context), names: [:])
        #expect(tuesday.first { $0.title == "Lunch" }?.kind == .oneDay)
        #expect(monday.first { $0.title == "Lunch" }?.kind == .classBlock)
    }
}
