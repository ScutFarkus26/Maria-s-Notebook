import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The library clean-up's MCP tools (plan "Library clean-up, safely") on
/// `LibraryCleanUpFixture`: `merge_lessons` is a dry run unless told
/// otherwise, a real run is refused without the app and a recent backup,
/// refusals come back as plain sentences, and files are named, never given
/// as paths. No case here makes a real merge or writes to the app's folder;
/// the merge itself is tested in `LessonMergeServiceTests`.
@Suite("MCP library clean-up tools")
@MainActor
struct MCPLibraryCleanUpToolTests {

    private func tool(_ name: String, for fixture: LibraryCleanUpFixture) throws -> MCPToolDefinition {
        let context = fixture.context
        let tools = MCPNotebookTools.makeTools(context: { context }, dependencies: { nil })
        return try #require(tools.first { $0.name == name })
    }

    /// The refusal's sentence, or nil when the call went through.
    private func refusal(_ call: () async throws -> String) async -> String? {
        do {
            _ = try await call()
            return nil
        } catch let error as MCPToolError {
            return error.message
        } catch {
            return "not an MCPToolError"
        }
    }

    @Test("merge_lessons is a dry run unless told otherwise, and the dry run changes nothing")
    func dryRunByDefault() async throws {
        let fixture = try LibraryCleanUpFixture.make()
        let before = fixture.census()

        let output = try await tool("merge_lessons", for: fixture).handler([
            "retired": .string(fixture.retiredID), "kept": .string(fixture.keptID)
        ])

        #expect(output.hasPrefix("Dry run: nothing was changed.\nMerge Long division"))
        #expect(output.contains("- Maya S: ") && output.contains("- Ben A: ") && output.contains("- Cleo P: "))
        #expect(!fixture.context.hasChanges)
        #expect(fixture.census().fingerprint == before.fingerprint)
        #expect(fixture.lesson(fixture.retiredID)?.isRetired == false)
    }

    @Test("A real merge without the app running is refused, and nothing changes")
    func realRunNeedsTheApp() async throws {
        let fixture = try LibraryCleanUpFixture.make()
        let before = fixture.census()
        let merge = try tool("merge_lessons", for: fixture)

        let message = await refusal {
            try await merge.handler([
                "retired": .string(fixture.retiredID), "kept": .string(fixture.keptID), "dry_run": .bool(false)
            ])
        }

        #expect(message?.contains("still starting") == true)
        #expect(!fixture.context.hasChanges)
        #expect(fixture.census().fingerprint == before.fingerprint)
    }

    @Test("A merge the service refuses comes back as its own plain sentence")
    func refusalIsPlain() async throws {
        let fixture = try LibraryCleanUpFixture.make()
        let merge = try tool("merge_lessons", for: fixture)

        let same = await refusal {
            try await merge.handler(["retired": .string(fixture.keptID), "kept": .string(fixture.keptID)])
        }
        #expect(same == LessonMergeService.MergeError.sameLesson.errorDescription)

        let missing = UUID().uuidString
        let unknown = await refusal {
            try await merge.handler(["retired": .string(missing), "kept": .string(fixture.keptID)])
        }
        #expect(unknown == LessonMergeService.MergeError.notFound(missing).errorDescription)
    }

    @Test("A real merge needs a backup from the last hour, and never one dated ahead of now")
    func backupWindow() {
        let now = Date()
        #expect(!LibraryCleanUp.hasRecentBackup(nil, now: now))
        #expect(LibraryCleanUp.hasRecentBackup(now.addingTimeInterval(-10 * 60), now: now))
        #expect(!LibraryCleanUp.hasRecentBackup(now.addingTimeInterval(-2 * 60 * 60), now: now))
        #expect(!LibraryCleanUp.hasRecentBackup(now.addingTimeInterval(10 * 60), now: now))
    }

    @Test("Census files and undo lists are named, never given as paths, and load back as saved")
    func namesOnly() throws {
        let fixture = try LibraryCleanUpFixture.make()
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("MCPLibraryCleanUpToolTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = LibraryCleanUpFiles(folder: folder)

        for bad in ["../Before.json", "Backups/Before.json", ".Before.json", "Before.txt", " ", "a:b.json"] {
            #expect(throws: LibraryCleanUpFiles.FileError.self, "\(bad)") { try files.url(for: bad) }
        }
        #expect(try files.url(for: " Before.json ").lastPathComponent == "Before.json")

        let census = fixture.census()
        try files.save(census, as: "Before.json")
        #expect(try files.load(LibraryCensus.self, named: "Before.json") == census)
        #expect(throws: LibraryCleanUpFiles.FileError.self) {
            try files.load(LibraryCensus.self, named: "After.json")
        }
    }

    @Test("rehearse_merge needs at least one merge and a backup from this session")
    func rehearsalNeedsABackup() async throws {
        let fixture = try LibraryCleanUpFixture.make()
        let rehearse = try tool("rehearse_merge", for: fixture)

        let none = await refusal { try await rehearse.handler(["merged": .array([])]) }
        #expect(none == "Give at least one merge to rehearse.")

        let pair: JSONValue = .object(["retired": .string(fixture.retiredID), "kept": .string(fixture.keptID)])
        let noBackup = await refusal { try await rehearse.handler(["merged": .array([pair])]) }
        #expect(noBackup?.hasPrefix("There's no backup from this session") == true)

        let half: JSONValue = .object(["retired": .string(fixture.retiredID)])
        let incomplete = await refusal { try await rehearse.handler(["merged": .array([half])]) }
        #expect(incomplete == "Each merge needs a retired and a kept lesson id.")
    }

    @Test("library_census reports the counts, a fingerprint and what it leaves out, and changes nothing")
    func censusThroughTheTool() async throws {
        let fixture = try LibraryCleanUpFixture.make()
        let output = try await tool("library_census", for: fixture).handler([:])

        #expect(output.contains("records point at lessons"))
        #expect(output.contains("\nFingerprint: "))
        #expect(output.contains("\nLeft out: "))
        #expect(!fixture.context.hasChanges)
    }
}
