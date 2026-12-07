import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Bug hunt 2026-10-17: Today in the Sample Class (#30) and the "N children
/// need a lesson" card while Today stays open (#41).
@Suite("Today (fix 10-17 St)")
@MainActor
struct TodayFix1017StTests {

    /// What each piece of EventKit work was asked to do, in order.
    @MainActor
    private final class Calls {
        var names: [String] = []
    }

    // MARK: - #30 Sample Class

    @Test("In the Sample Class, Today's calendar sync does nothing")
    func sampleClassLeavesEventKitAlone() async {
        for isSample in [true, false] {
            let calls = Calls()
            let sync = TodayEventKitSync(
                isSampleClassroom: isSample,
                calendar: { calls.names.append("calendar") }
            )
            await sync.syncCalendarEvents()
            #expect(calls.names == (isSample ? [] : ["calendar"]), "sample: \(isSample)")
        }
    }

    @Test("Today knows the Sample Class from its graph")
    func liveSyncKnowsTheSampleClass() throws {
        let stack = try CoreDataTestHelpers.makeInMemoryStack()
        let sample = AppDependencies(coreDataStack: stack, isSampleClassroom: true)
        #expect(TodayEventKitSync(dependencies: sample).isSampleClassroom)
        #expect(!TodayEventKitSync(dependencies: try CoreDataTestHelpers.makeDependencies()).isSampleClassroom)
    }
}
