import Foundation
import Testing
@testable import Daybook_Assistant

/// The Classroom sheet became Settings (Assistant audit 2026-12-04, item 9)
/// and the Assistant's words were made one set (item 7): Here, Pickup time,
/// children, one-line footers.
@Suite("Assistant Settings and wording")
@MainActor
struct AssistantSettingsAndWordingTests {

    @Test("Settings is called Settings, behind a gear, with one hint everywhere")
    func settingsButton() {
        #expect(AssistantClassroomSheet.title == "Settings")
        #expect(AssistantClassroomSheet.buttonImage == "gearshape")
        #expect(AssistantClassroomSheet.buttonHint.hasPrefix("Your name, ParentLocker, reminders"))
    }

    @Test("Every footer is one short line")
    func oneLineFooters() {
        let footers = [
            AssistantClassroomSheet.reminderFooter, AssistantClassroomSheet.lookFooter,
            AssistantClassroomSheet.helpFooter, AssistantParentLockerSection.signedOutFooter,
            AssistantParentLockerSection.signedInFooter
        ]
        for footer in footers {
            #expect(!footer.contains("\n"), "\(footer)")
            #expect(footer.count <= 100, "\(footer)")
        }
    }

    @Test("The Assistant says Here, not Present")
    func here() {
        #expect(AttendanceStatus.present.displayName == "Here")
        #expect(AttendanceTile.voiceOverHint(tapTarget: .present, reason: "") == "Double tap to mark here")
    }

    @Test("Early pickup is a pickup time")
    func pickupTime() {
        #expect(AttendanceStatusMenu.setPickupTitle == "Set Pickup Time…")
    }

    @Test("The front desk's checking line")
    func checking() {
        #expect(AssistantFrontDeskRow.checkingText == "Checking whether it's already been sent…")
    }
}
