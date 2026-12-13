import Foundation
import Testing
@testable import CosmicDaybook

/// `notebook_status` › `problems`: every recorded problem, Sync History's and
/// the rest, readable by Claude (Danny, 2026-12-13).
@Suite("notebook_status problems: every recorded problem, newest first")
@MainActor
struct MCPProblemsViewTests {

    private struct Fixture {
        let syncHistory: SyncEventLogger
        let problems: SyncEventLogger
        let defaults: UserDefaults
        let suiteName: String

        func cleanUp() { defaults.removePersistentDomain(forName: suiteName) }
    }

    private func makeFixture() throws -> Fixture {
        let suiteName = "mcp-problems-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        return Fixture(
            syncHistory: SyncEventLogger(defaults: defaults, storageKey: "sync", saveDelay: .seconds(600)),
            problems: SyncEventLogger(defaults: defaults, storageKey: "problems", saveDelay: .seconds(600)),
            defaults: defaults,
            suiteName: suiteName
        )
    }

    private func describe(_ fixture: Fixture) -> String {
        MCPNotebookTools.describeProblems(
            syncHistory: fixture.syncHistory, problems: fixture.problems, defaults: fixture.defaults
        )
    }

    @Test("Both logs' problems are merged newest first, with details; routine rows are left out")
    func mergesBothLogs() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        let start = Date()
        fixture.syncHistory.now = { start }
        fixture.syncHistory.log(
            "calendar", status: "error", message: "Couldn't sync with Calendar", detail: "No access"
        )
        fixture.syncHistory.log("cloudkit", status: "success", message: "Sent changes to iCloud")
        fixture.problems.now = { start.addingTimeInterval(60) }
        fixture.problems.log("backup", status: "error", message: "Couldn't save the backup", detail: "Disk full")

        let text = describe(fixture)
        #expect(text.contains("2 problem(s) recorded"))
        #expect(!text.contains("Sent changes to iCloud"))
        let backup = try #require(text.range(of: "Backup: Couldn't save the backup — Disk full"))
        let calendar = try #require(text.range(of: "Calendar: Couldn't sync with Calendar — No access"))
        #expect(backup.lowerBound < calendar.lowerBound)
    }

    @Test("No problems says so; a failed last launch is named first")
    func emptyAndStoreError() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        #expect(describe(fixture) == "No problems recorded on this device.")
        fixture.defaults.set("The store is damaged", forKey: UserDefaultsKeys.lastStoreErrorDescription)
        #expect(describe(fixture).hasPrefix("The notebook couldn't open its data at its last failed launch: "))
    }

    @Test("ProblemReport hands a problem to the sink on the main actor")
    func reportReachesSink() async throws {
        let previous = ProblemReport.sink
        defer { ProblemReport.sink = previous }
        var received: [(String, String, String?)] = []
        ProblemReport.sink = { area, message, detail in received.append((area, message, detail)) }

        ProblemReport.record("tide", "Couldn't reach Tide", detail: "timed out")

        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(10)
        while received.isEmpty, clock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        #expect(received.count == 1)
        #expect(received.first?.0 == "tide")
        #expect(received.first?.2 == "timed out")
    }
}
