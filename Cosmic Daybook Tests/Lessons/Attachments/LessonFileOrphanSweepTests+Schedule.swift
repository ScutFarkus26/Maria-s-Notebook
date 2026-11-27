import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The sweep's schedule, its ledger and how data_checks words its counts.
extension LessonFileOrphanSweepTests {
    // MARK: - Schedule, ledger, wording

    @Test("The sweep is due weekly; a ledger kept for another store starts over")
    func scheduleAndLedger() throws {
        #expect(Sweep.isDue(lastRun: nil, now: Self.now))
        #expect(!Sweep.isDue(lastRun: Self.now.addingTimeInterval(-6 * Self.day), now: Self.now))
        #expect(Sweep.isDue(lastRun: Self.now.addingTimeInterval(-7 * Self.day), now: Self.now))
        #expect(Sweep.isDue(lastRun: Self.now.addingTimeInterval(Self.day), now: Self.now), "a clock that ran ahead")

        let kept = ledger(["a.pdf"])
        #expect(kept.forStore("store") == kept)
        #expect(kept.forStore("rebuilt").firstSeen.isEmpty)

        let defaults = try #require(UserDefaults(suiteName: "LessonFileOrphanSweepTests-\(UUID().uuidString)"))
        Sweep.saveLedger(kept, to: defaults)
        #expect(Sweep.loadLedger(from: defaults) == kept)
    }

    @Test("data_checks says what the last sweep found, in plain words")
    func dataChecksWording() throws {
        #expect(MCPNotebookTools.describeLessonFileSweep(nil).contains("not checked yet"))
        var report = Sweep.Report(ranAt: Self.now)
        #expect(MCPNotebookTools.describeLessonFileSweep(report).hasSuffix(": none."))
        report.unreferencedFiles = 3
        report.unreferencedBytes = 3_000_000
        report.trashedFiles = 1
        report.trashedBytes = 1_000_000
        report.notDownloaded = 1
        let text = MCPNotebookTools.describeLessonFileSweep(report)
        #expect(text.contains("3 files, 3 MB."))
        #expect(text.contains("Moved to the Trash: 1 file, 1 MB."))
        #expect(text.contains("Waiting: 1 file."))
        #expect(text.contains("Left alone: 1 file not downloaded"))

        let defaults = try #require(UserDefaults(suiteName: "LessonFileOrphanSweepTests-\(UUID().uuidString)"))
        defaults.set(try JSONEncoder().encode(report), forKey: UserDefaultsKeys.lessonFileSweepReport)
        let stack = try CoreDataTestHelpers.makeInMemoryStack()
        let output = try MCPNotebookTools.describeDataChecks(
            arguments: ["check": .string(DataChecks.lessonFiles)], in: stack.viewContext, defaults: defaults
        )
        #expect(output.contains("Moved to the Trash: 1 file, 1 MB."))
        #expect(!output.contains("Birthdays"))
    }
}
