import Foundation
import Testing
@testable import CosmicDaybook

/// The line under Settings › Schedules' Add button names only the blocks it
/// would add (it said lunch and recess when only quiet time was missing).
@Suite("Schedules standard blocks line")
@MainActor
struct SchedulesStandardBlocksLineTests {

    @Test("All three missing: all three named")
    func allThree() {
        #expect(
            SchedulesSettingsTime.standardBlocksLine(["Lunch", "Recess", "Quiet time"])
                == "Lunch 11:30–12:30, recess 12:30–1:00 and quiet time 1:00–1:30, Monday to Friday. "
                + "Change them later on the Schedules page."
        )
    }

    @Test("Only quiet time missing: only quiet time named")
    func quietTimeOnly() {
        #expect(
            SchedulesSettingsTime.standardBlocksLine(["Quiet time"])
                == "Quiet time 1:00–1:30, Monday to Friday. Change it later on the Schedules page."
        )
    }

    @Test("Two missing, in the day's order")
    func two() {
        #expect(
            SchedulesSettingsTime.standardBlocksLine(["Quiet time", "Lunch"])
                == "Lunch 11:30–12:30 and quiet time 1:00–1:30, Monday to Friday. "
                + "Change them later on the Schedules page."
        )
        #expect(SchedulesSettingsTime.standardBlocksLine([]).isEmpty)
    }
}
