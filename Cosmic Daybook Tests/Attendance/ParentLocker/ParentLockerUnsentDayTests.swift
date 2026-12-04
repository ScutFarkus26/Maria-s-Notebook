import Foundation
import Testing
@testable import CosmicDaybook

/// What the sync says about a send it still owes (Assistant audit
/// 2026-12-04, item 1): `owesSendToday`, which the Assistant's "hasn't
/// reached ParentLocker yet" nudge follows, and `onUnsentDayDropped`, told
/// when a new day drops a send still owed, at midnight or at the first
/// launch after. And Close Arrival's Undo, 10 s since then.
@Suite("ParentLocker sends still owed")
@MainActor
struct ParentLockerUnsentDayTests {

    typealias Device = ParentLockerTestDevice

    let site = FakeParentLocker()
    let clock = FakeParentLockerClock(Device.morning)

    private static let fullMarks: [UUID: ParentLockerPlanner.DayMark] = [
        Device.wren: Device.mark(.present), Device.june: Device.mark(.tardy),
        Device.marisol: Device.mark(.present), Device.odile: Device.mark(.present),
        Device.bea: Device.mark(.absent, reason: "sick")
    ]

    /// Days the sync said it dropped with a send owed.
    final class Dropped {
        var days: [Date] = []
    }

    @Test("Close Arrival's Undo lasts 10 s, and the send still goes well before the guide's backstop")
    func undoWindow() {
        #expect(ParentLockerSync.closeArrivalUndoWindow == 10)
        let sendsAt = ParentLockerSync.closeArrivalUndoWindow + ParentLockerSync.sendAfterUndo
        #expect(sendsAt < ParentLockerSync.backstopWait)
    }

    @Test("Close Arrival & Send is owed until it has gone")
    func owedUntilSent() async {
        let device = Device(site: site, clock: clock, marks: Self.fullMarks)
        #expect(!device.sync.owesSendToday, "nothing owed before arrival closes")
        device.sync.closeArrivalSend(on: Device.morning)
        #expect(device.sync.owesSendToday)
        clock.advance(by: ParentLockerSync.closeArrivalUndoWindow + ParentLockerSync.sendAfterUndo)
        await device.sync.runDue()
        #expect(device.store.recordedSends.count == 1)
        #expect(!device.sync.owesSendToday, "the send record landed")
    }

    @Test("Undo takes the owed send away")
    func undoClearsIt() {
        let device = Device(site: site, clock: clock, marks: Self.fullMarks)
        device.sync.closeArrivalSend(on: Device.morning)
        device.sync.cancelCloseArrivalSend()
        #expect(!device.sync.owesSendToday)
    }

    @Test("A send that couldn't reach ParentLocker stays owed while it waits to retry")
    func failedSendStaysOwed() async {
        site.failuresLeft = 100
        let device = Device(site: site, clock: clock, marks: Self.fullMarks)
        device.sync.closeArrivalSend(on: Device.morning)
        clock.advance(by: ParentLockerSync.closeArrivalUndoWindow + ParentLockerSync.sendAfterUndo)
        await device.sync.runDue()
        #expect(device.store.recordedSends.isEmpty)
        #expect(device.sync.owesSendToday)
    }

    @Test("Midnight with the send still owed: the sync says which day it dropped")
    func midnightDrop() {
        let dropped = Dropped()
        let device = Device(site: site, clock: clock, marks: Self.fullMarks)
        device.sync.onUnsentDayDropped = { dropped.days.append($0) }
        device.sync.closeArrivalSend(on: Device.morning)
        clock.advance(by: 24 * 60 * 60)
        device.sync.dayChanged()
        #expect(dropped.days == [AppCalendar.startOfDay(Device.morning)])
        #expect(!device.sync.owesSendToday, "the new day owes nothing")
    }

    @Test("Midnight with nothing owed says nothing")
    func midnightNothingOwed() async {
        let dropped = Dropped()
        let device = Device(site: site, clock: clock, marks: Self.fullMarks)
        device.sync.onUnsentDayDropped = { dropped.days.append($0) }
        device.sync.closeArrivalSend(on: Device.morning)
        clock.advance(by: ParentLockerSync.closeArrivalUndoWindow + ParentLockerSync.sendAfterUndo)
        await device.sync.runDue()
        clock.advance(by: 24 * 60 * 60)
        device.sync.dayChanged()
        #expect(dropped.days.isEmpty)
    }

    @Test("The first launch the next morning says which day it dropped")
    func relaunchDrop() {
        let unsent = ParentLockerMemoryUnsentStore()
        let device = Device(site: site, clock: clock, unsent: unsent, marks: Self.fullMarks)
        device.sync.closeArrivalSend(on: Device.morning)
        device.sync.stop()
        #expect(unsent.load()?.owedASend == true)

        clock.advance(by: 24 * 60 * 60)
        let site = self.site
        let dropped = Dropped()
        var dependencies = ParentLockerSync.Dependencies(store: device.store)
        dependencies.secrets = device.secrets
        dependencies.makeTransport = { _, cookies, _ in FakeParentLockerTransport(site: site, cookies: cookies) }
        dependencies.policy = .live
        dependencies.clock = clock
        dependencies.unsent = unsent
        dependencies.background = FakeParentLockerBackground()
        dependencies.importsExpected = false
        let relaunched = ParentLockerSync(dependencies: dependencies)
        relaunched.onUnsentDayDropped = { dropped.days.append($0) }
        relaunched.start(watching: nil)
        #expect(dropped.days == [AppCalendar.startOfDay(Device.morning)])
        #expect(unsent.load() == nil, "yesterday's owed is gone")
    }

    @Test("What's owed reads its day back, and only a send counts as owed")
    func unsentReadsBack() {
        let day = AppCalendar.startOfDay(Device.morning)
        var saved = ParentLockerUnsent(
            day: AppCalendar.dayID(day), children: [Device.wren], wholeClass: false, arrivalClosed: false
        )
        #expect(saved.owedDayStart == day)
        #expect(!saved.owedASend, "a mark before arrival closed owes nothing yet")
        saved.arrivalClosed = true
        #expect(saved.owedASend)
        saved = ParentLockerUnsent(day: "day_x", children: [], wholeClass: true, arrivalClosed: false)
        #expect(saved.owedDayStart == nil)
        #expect(saved.owedASend)
    }
}
