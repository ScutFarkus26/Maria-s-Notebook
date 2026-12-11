import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Bug hunt 2026-10-17, review (b): the MCP day formatter's zone (#35).
/// (#9, `mark_supplies`' stages, went with Restock on 2026-12-10.)
@Suite("MCP days (Fix1017 review b)")
@MainActor
struct MCPOrdersAndDaysFix1017ReviewB {

    // MARK: - #35 The day formatter is kept per time zone

    /// AppCalendar's zone (`autoupdatingCurrent`) follows the Mac's system
    /// zone, not the app's default zone, so a test can't move it; a change of
    /// zone with the app open is a device check. What can be checked: the
    /// MCP formatter is made for AppCalendar's zone, and a formatter made
    /// for a zone keeps it. The old one was a single formatter with no zone
    /// of its own, so it changed under every caller holding it, and whether
    /// it followed the Mac's zone was never certain.
    @Test("#35 MCPNotebookTools.isoDay is made for AppCalendar's zone, and each zone's formatter keeps it")
    func isoDayKeptPerZone() throws {
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let losAngeles = try #require(TimeZone(identifier: "America/Los_Angeles"))
        // 2026-10-17 03:00 UTC: the 17th in Tokyo, still the 16th in Los Angeles.
        let instant = Date(timeIntervalSince1970: 1_792_206_000)

        #expect(MCPNotebookTools.isoDay.timeZone.identifier == AppCalendar.shared.timeZone.identifier)

        let inTokyo = DateFormatters.isoDayPOSIX(in: tokyo)
        let inLosAngeles = DateFormatters.isoDayPOSIX(in: losAngeles)
        #expect(inTokyo !== inLosAngeles)
        #expect(inTokyo.timeZone.identifier == "Asia/Tokyo")
        #expect(inTokyo.string(from: instant) == "2026-10-17")
        #expect(inLosAngeles.timeZone.identifier == "America/Los_Angeles")
        #expect(inLosAngeles.string(from: instant) == "2026-10-16")
        // The same zone again reuses the last formatter.
        #expect(DateFormatters.isoDayPOSIX(in: losAngeles) === inLosAngeles)
    }
}
