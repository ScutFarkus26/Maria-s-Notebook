import Foundation
import Testing
@testable import CosmicDaybook

/// Bug hunt 2026-12-15: a plan with a set time was timed wherever the list's
/// order put it, so another lesson (or a meeting) could land on its time.
@Suite("Up next times a set-time lesson at its time")
struct UpNextSetTimeTimingTests {

    private static let day = Date(timeIntervalSince1970: 1_797_000_000)

    @Test("A lesson set for 9:00 is timed then, and the others step around it")
    func setTimeHoldsItsPlace() {
        let monday = AppCalendar.shared.startOfDay(for: Self.day)
        let timingDay = UpNextTimingDay(day: monday, start: 8 * 60 + 45, cleanUp: 15 * 60 + 15)
        let items = [
            UpNextTimingItem(id: "open", children: ["A"], length: 30, plannedDay: monday),
            UpNextTimingItem(id: "nine", children: ["D"], length: 30, plannedDay: monday, setMinute: 9 * 60),
            UpNextTimingItem(id: "set", children: ["B"], length: 30, plannedDay: monday, setMinute: 13 * 60),
            UpNextTimingItem(id: "next", children: ["C"], length: 30, plannedDay: monday)
        ]
        let result = UpNextTiming.schedule(items, days: [timingDay], nowMinute: nil)
        let byID = Dictionary(uniqueKeysWithValues: result.items.map { ($0.id, $0) })
        #expect(byID["nine"]?.start == 9 * 60)
        #expect(byID["set"]?.start == 13 * 60)
        #expect(byID["set"]?.dayIndex == 0)
        // 8:45 would run into 9:00, so the first open lesson steps past it.
        #expect(byID["open"]?.start == 9 * 60 + 30)
        // Nothing open overlaps a set time.
        for item in result.items where item.id != "nine" && item.id != "set" {
            let (start, end) = (item.start, item.end)
            #expect(!(start < 9 * 60 + 30 && end > 9 * 60))
            #expect(!(start < 13 * 60 + 30 && end > 13 * 60))
        }
    }
}
