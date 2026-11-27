import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

// Domain logic review 2026-11-20, A5: Settings showed the email's recipients,
// name order and grouping from this device's preferences while the email
// itself was written from the shared row, so a device whose preferences were
// behind showed one thing and sent another. Settings now shows the row; the
// preferences stand in only before there is one.

@Suite("Attendance Settings shows the shared row (domain logic A5)")
@MainActor
struct AttendanceSettingsShownRowTests {

    private static let preferences = AttendanceEmailLog.Settings(
        isEnabled: true, toAddresses: "office@school.org", nameOrder: .firstLast, groupByLevel: false
    )

    private static let earlier = Date(timeIntervalSinceReferenceDate: 813_000_000)

    @Test("Settings shows the email's recipients and format from the shared row, not this device's copy")
    func settingsShowsTheRowsEmailFields() throws {
        let guide = try CoreDataTestHelpers.makeContext()
        let fromMac = AttendanceEmailLog.Settings(
            isEnabled: false, toAddresses: "front@school.org, nurse@school.org",
            nameOrder: .lastFirst, groupByLevel: true
        )
        #expect(AttendanceEmailLog.saveSettings(fromMac, role: .leadGuide, now: Self.earlier, in: guide))
        #expect(CoreDataTestHelpers.save(guide))
        // This iPad's preferences are behind: the old office, first-last, no grouping.
        let device = try AttendanceSettingsTestDevice(preferences: Self.preferences)

        let row = try #require(AttendanceEmail.shownRow(in: guide, isSampleClass: false))
        let shown = AttendanceEmail.shownSettings(row: row, preferences: device.preferences, isSampleClass: false)
        #expect(shown.toAddresses == "front@school.org, nurse@school.org")
        #expect(shown.nameOrder == .lastFirst)
        #expect(shown.groupByLevel)
        #expect(!shown.isEnabled, "the switch the email reads")
        let sent = AttendanceEmail.emailSettings(in: guide, isSampleClass: false, preferences: device.preferences)
        #expect(shown == sent, "Settings shows what the email is written from")

        // With no row yet, this device's preferences stand in.
        #expect(AttendanceEmail.shownSettings(row: nil, preferences: device.preferences, isSampleClass: false)
            == Self.preferences)
    }

    @Test("While ParentLocker is picked, the email switch shows the guide's own, which the row holds off")
    func parentLockerKeepsTheGuidesSwitch() {
        var row = Self.preferences
        row.sendMethod = .parentLocker
        row.isEnabled = false
        row.toAddresses = "front@school.org"
        var preferences = Self.preferences
        preferences.toAddresses = "old@school.org"

        let shown = AttendanceEmail.shownSettings(row: row, preferences: preferences, isSampleClass: false)
        #expect(shown.isEnabled)
        #expect(shown.toAddresses == "front@school.org")
        #expect(shown.sendMethod == .parentLocker)

        let sample = AttendanceEmail.shownSettings(row: row, preferences: preferences, isSampleClass: true)
        #expect(!sample.isEnabled, "the Sample Class shows its own row whole")
    }

    @Test("The addresses stay as typed once written, until the row holds others")
    func typedAddressesStayUntilTheRowMoves() {
        var drafts = AttendanceSettingsDrafts()
        let typed = "front@school.org nurse@school.org "
        drafts.addressesAsTyped = typed
        drafts.paused = AttendanceSettingsEdit(toAddresses: typed)
        #expect(drafts.addresses(shown: "office@school.org") == typed)

        // The pause writes them; the row holds them tidied.
        let tidied = AttendanceEmail.sharedAddressLine(typed)
        #expect(tidied != typed)
        _ = drafts.takePaused()
        drafts.settle(rowAddresses: tidied)
        #expect(drafts.addresses(shown: tidied) == typed, "the text doesn't move under the cursor")

        // Another device changes them: the row's show.
        drafts.settle(rowAddresses: "office@school.org")
        #expect(drafts.addressesAsTyped == nil)
        #expect(drafts.addresses(shown: "office@school.org") == "office@school.org")
    }
}
