import Foundation
import Testing
@testable import CosmicDaybook

/// The rest of the classroom's clock (domain logic review A4): what Claude
/// passes and reads back over MCP, and the pickers' calendar, are on the
/// classroom's zone, not the device's.
///
/// The MCP test only runs with the test host's own zone shifted:
/// `TEST_RUNNER_TZ=GMT-0800` on the `xcodebuild test-without-building` line.
/// Without it, it reports as skipped.
@Suite("Classroom clock for MCP and pickers")
@MainActor
struct ClassroomClockTests {

    private static let newYork = "America/New_York"

    nonisolated private static var shiftedZone: String? { ProcessInfo.processInfo.environment["TZ"] }

    @Test(
        "Claude's days, times and weekdays read on the class's clock on a device elsewhere",
        .enabled(if: ClassroomClockTests.shiftedZone != nil)
    )
    func mcpReadsTheClassroomClock() throws {
        #expect(TimeZone.current.identifier == Self.shiftedZone)
        let classroom = AppCalendar.calendar(inZone: Self.newYork)
        try #require(classroom.timeZone.secondsFromGMT() != TimeZone.current.secondsFromGMT())
        let midnight = try #require(classroom.date(from: DateComponents(year: 2026, month: 11, day: 20)))
        let nine = midnight.addingTimeInterval(9 * 3_600)
        // 23:30 in class is already Saturday by a clock further east, and
        // still Friday by one further west: either way the device's own clock
        // would print another time.
        let late = midnight.addingTimeInterval(23.5 * 3_600)

        try AppCalendar.$pinnedForTesting.withValue(classroom) {
            let parsed = try MCPNotebookTools.dayArgument(["date": .string("2026-11-20")], "date")
            #expect(parsed == midnight)
            #expect(MCPNotebookTools.dayString(parsed) == "2026-11-20")
            #expect(MCPNotebookTools.timeString(nine) == "09:00")
            #expect(MCPNotebookTools.timeString(late) == "23:30")
            #expect(MCPNotebookTools.weekdayName(nine) == "Friday")
            #expect(MCPNotebookTools.weekdayName(late) == "Friday")
        }
    }

    @Test("A picker's calendar keeps its locale and first weekday, and takes the class's zone")
    func pickerCalendarTakesTheZone() {
        let tokyo = AppCalendar.calendar(inZone: "Asia/Tokyo")
        var screen = Calendar(identifier: .gregorian)
        screen.locale = Locale(identifier: "en_GB")
        screen.firstWeekday = 2
        screen.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .current

        let clock = AppCalendar.$pinnedForTesting.withValue(tokyo) { AppCalendar.onClassroomClock(screen) }
        #expect(clock.timeZone.identifier == "Asia/Tokyo")
        #expect(clock.locale?.identifier == "en_GB")
        #expect(clock.firstWeekday == 2)
    }
}
