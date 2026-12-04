import Foundation
import CoreData
import CloudKit
import SwiftUI
import UserNotifications
import Testing
@testable import Daybook_Assistant

extension AssistantIdentitySuites {

    // Onboarding: what this iPhone remembers about the intro and setup, the
    // practice grid's marks, and the reminder time the setup page edits.
    @Suite("Assistant onboarding")
    @MainActor
    struct AssistantOnboardingTests {

        // MARK: - Remembered

        @Test("A new iPhone hasn't seen the intro; reaching the invitation page remembers it")
        func introSeen() {
            let defaults = AssistantTestSupport.makeDefaults()
            #expect(!AssistantOnboarding.introSeen(defaults))
            AssistantOnboarding.markIntroSeen(defaults)
            #expect(AssistantOnboarding.introSeen(defaults))
        }

        @Test("Setup shows until it's finished")
        func setupUntilDone() {
            let defaults = AssistantTestSupport.makeDefaults()
            #expect(AssistantOnboarding.needsSetup(isSample: false, defaults: defaults))
            AssistantOnboarding.markSetupDone(defaults)
            #expect(!AssistantOnboarding.needsSetup(isSample: false, defaults: defaults))
        }

        @Test("The sample class never shows setup")
        func noSetupOverSample() {
            let defaults = AssistantTestSupport.makeDefaults()
            #expect(!AssistantOnboarding.needsSetup(isSample: true, defaults: defaults))
        }

        @Test("A name restored from iCloud fills an empty name field, never over what she's typed")
        func restoredNameFills() {
            #expect(AssistantNameSheet.restoredName(typed: "", stored: "Rivka") == "Rivka")
            #expect(AssistantNameSheet.restoredName(typed: "  ", stored: " Rivka ") == "Rivka")
            #expect(AssistantNameSheet.restoredName(typed: "Chana", stored: "Rivka") == nil)
            #expect(AssistantNameSheet.restoredName(typed: "", stored: nil) == nil)
            #expect(AssistantNameSheet.restoredName(typed: "", stored: "   ") == nil)
        }

        // MARK: - Her name in the classroom's list

        @Test("Saving her name sets her row in the classroom's list, and passes a new row on to go into the share")
        func nameJoinsTheList() async throws {
            let stack = try AssistantTestSupport.makeStack()
            let context = stack.viewContext
            var saves: [[NSManagedObject]] = []
            let save = { (context: NSManagedObjectContext, created: [NSManagedObject]) -> Bool in
                saves.append(created)
                return context.safeSave()
            }
            try await AssistantRestockTestSupport.asIdentity("_ana", named: nil) {
                #expect(await AssistantNameStore.setInList("Ana", in: context, save: save))
                let first = try #require(saves.first?.first as? CDClassroomPerson)
                #expect(first.recordName == "_ana")
                #expect(first.role == .assistant)
                #expect(first.displayName == "Ana")
                #expect(!context.hasChanges)

                // A rename updates the same row; nothing new goes into the share.
                #expect(await AssistantNameStore.setInList("Anna", in: context, save: save))
                #expect(saves.count == 2)
                #expect(saves[1].isEmpty)
                #expect(context.safeFetch(CDFetchRequest(CDClassroomPerson.self)).map(\.displayName) == ["Anna"])
                #expect(ClassroomNames.snapshot(in: context).name(forRecordName: "_ana") == "Anna")
                #expect(ClassroomIdentity.displayName == "Anna")

                // The same name again saves nothing.
                #expect(await AssistantNameStore.setInList("Anna", in: context, save: save))
                #expect(saves.count == 2)
            }
        }

        @Test("Before her record name is known her name waits, and launch writes it to the list once it is")
        func nameWaitsForRecordName() async throws {
            let stack = try AssistantTestSupport.makeStack()
            let context = stack.viewContext
            await AssistantRestockTestSupport.asIdentity(nil, named: nil) {
                var saved = false
                #expect(await AssistantNameStore.setInList("Ana", in: context) { _, _ in
                    saved = true
                    return true
                })
                #expect(!saved)
                #expect(ClassroomIdentity.displayName == "Ana")
                #expect(ClassroomIdentity.nameWaitingAs == .assistant)
                #expect(context.safeFetch(CDFetchRequest(CDClassroomPerson.self)).isEmpty)

                // Launch: iCloud says who she is, then the waiting name is written.
                ClassroomIdentity.currentUserRecordName = "_ana"
                #expect(await AssistantNameStore.writeWaitingName(in: context, container: nil))
                let rows = context.safeFetch(CDFetchRequest(CDClassroomPerson.self))
                #expect(rows.map(\.displayName) == ["Ana"])
                #expect(rows.map(\.recordName) == ["_ana"])
                #expect(!context.hasChanges)
                #expect(ClassroomIdentity.nameWaitingAs == nil)
                #expect(ClassroomIdentity.displayName == "Ana", "her own marks are still stamped with it")

                // The next launch has nothing to write.
                #expect(await !AssistantNameStore.writeWaitingName(in: context, container: nil))
            }
        }

        @Test("Another account signing in: a name waiting from the last account never goes into the new one's row")
        func waitingNameForgottenForNewAccount() async throws {
            let stack = try AssistantTestSupport.makeStack()
            let context = stack.viewContext
            await AssistantRestockTestSupport.asIdentity("_bea", named: "Ana") {
                let bea = CDClassroomPerson(context: context)
                if let store = RestockService.destinationStore(for: .assistant, in: context) {
                    context.assign(bea, to: store)
                }
                bea.id = UUID()
                bea.recordName = "_bea"
                bea.role = .assistant
                bea.displayName = "Bea"
                bea.createdAt = Date(timeIntervalSince1970: 1_790_000_000)
                bea.modifiedAt = bea.createdAt
                #expect(context.safeSave())
                ClassroomNames.markWaiting(as: .assistant)

                AssistantNameStore.forgetForNewAccount()
                #expect(ClassroomIdentity.nameWaitingAs == nil)
                await AssistantNameStore.writeWaitingName(in: context, container: nil)
                #expect(bea.displayName == "Bea")
            }
        }

        @Test("A name she gave before the list existed joins it at launch without her typing it again")
        func olderNameJoinsAtLaunch() async throws {
            let stack = try AssistantTestSupport.makeStack()
            let context = stack.viewContext
            await AssistantRestockTestSupport.asIdentity("_ana", named: "Ana") {
                #expect(await AssistantNameStore.writeWaitingName(in: context, container: nil))
                #expect(ClassroomNames.snapshot(in: context).name(forRecordName: "_ana") == "Ana")
            }
        }

        @Test("The sample class's guide has a name in the sample's own list")
        func sampleGuideName() throws {
            let sample = try AssistantSampleClass.makeStack()
            let names = ClassroomNames.snapshot(in: sample.viewContext)
            #expect(names.guideName == AssistantSampleClass.guideName)
            #expect(names.name(forRecordName: AssistantSampleClass.guideRecordName) == "Ms. Rivera")
            #expect(sample.viewContext.safeFetch(CDFetchRequest(CDClassroomPerson.self)).count == 1)
        }

        // MARK: - Practice grid

        @Test("During arrival a tap marks here and a second tap takes it back")
        func arrivalTaps() {
            var roll = AssistantPracticeRoll()
            roll.tap("Maya")
            #expect(roll.status(of: "Maya") == .present)
            #expect(roll.hereCount == 1)
            #expect(roll.unmarkedCount == AssistantPracticeRoll.names.count - 1)
            roll.tap("Maya")
            #expect(roll.status(of: "Maya") == .unmarked)
            #expect(roll.hereCount == 0)
        }

        @Test("Close Arrival marks everyone left absent, and the marks already made stay")
        func closeArrival() {
            var roll = AssistantPracticeRoll()
            roll.tap("Ari")
            roll.tap("Noah")
            roll.closeArrival()
            #expect(roll.phase == .late)
            #expect(roll.status(of: "Ari") == .present)
            #expect(roll.status(of: "Leah") == .absent)
            #expect(roll.hereCount == 2)
            #expect(roll.absentCount == AssistantPracticeRoll.names.count - 2)
            #expect(roll.unmarkedCount == 0)
        }

        @Test("After arrival a tap marks an absent child late, and a second tap takes it back")
        func lateTaps() {
            var roll = AssistantPracticeRoll()
            roll.tap("Ari")
            roll.closeArrival()
            roll.tap("Leah")
            #expect(roll.status(of: "Leah") == .tardy)
            #expect(roll.hereCount == 2)
            roll.tap("Leah")
            #expect(roll.status(of: "Leah") == .absent)
            // A child already here is left alone, as on the real grid.
            roll.tap("Ari")
            #expect(roll.status(of: "Ari") == .present)
        }

        @Test("Start Over clears the marks and reopens arrival")
        func startOver() {
            var roll = AssistantPracticeRoll()
            roll.tap("Ari")
            roll.closeArrival()
            roll.reset()
            #expect(roll == AssistantPracticeRoll())
            #expect(roll.phase == .arrival)
        }

        // MARK: - Reminder time

        @Test("The reminder picker reads and writes minutes after midnight")
        func reminderTime() throws {
            let stored = StoredMinutes()
            let binding = Binding(get: { stored.value }, set: { stored.value = $0 })
            let time = ArrivalReminder.timeOfDay(binding)
            let parts = Calendar.current.dateComponents([.hour, .minute], from: time.wrappedValue)
            #expect(parts.hour == 8)
            #expect(parts.minute == 15)

            time.wrappedValue = try #require(
                Calendar.current.date(bySettingHour: 7, minute: 40, second: 0, of: Date())
            )
            #expect(stored.value == 7 * 60 + 40)
        }

        @Test("The reminder time is a clock time on the Sundays the clocks change", arguments: [
            DateComponents(year: 2026, month: 11, day: 1),
            DateComponents(year: 2027, month: 3, day: 14)
        ])
        func reminderTimeOnClockChangeDays(day: DateComponents) throws {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try #require(TimeZone(identifier: "America/Chicago"))
            let date = try #require(calendar.date(from: day))

            let time = try #require(
                FrontDeskEmailReminder.clockTime(ArrivalReminder.defaultMinutes, on: date, calendar: calendar)
            )

            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: time)
            #expect(parts.year == day.year && parts.month == day.month && parts.day == day.day)
            #expect(parts.hour == 8)
            #expect(parts.minute == 15)
        }
    }
}

/// The setting a binding writes through, as `@AppStorage` would hold it.
private final class StoredMinutes: @unchecked Sendable {
    var value = ArrivalReminder.defaultMinutes
}

// Bug hunt 2026-10-20, onboarding (#20, #24, #25): Not Now on setup's
// reminder page left the front-desk reminder on, so iOS still asked about
// notifications; a refusal in setup still read "Arrival reminder 8:15 AM";
// an iCloud status CloudKit couldn't tell read "Signed in to iCloud"; and
// the tabs' name sheet could open over the first-run prompt's.
@Suite("Assistant onboarding: Not Now, refusals and iCloud status")
@MainActor
struct AssistantOnboardingNotificationsTests {

    private let defaults = AssistantTestSupport.makeDefaults()

    // MARK: - #20 Not Now

    @Test("Not Now turns off the front-desk reminder too, so nothing asks about notifications")
    func notNowTurnsBothOff() {
        AssistantSetupReminder.decline(defaults)
        #expect(!ArrivalReminder.isEnabled(defaults))
        #expect(!FrontDeskEmailReminder.isEnabled(defaults))
    }

    @Test("Turn On after Not Now turns both back on")
    func turnOnAfterNotNow() async {
        AssistantSetupReminder.decline(defaults)
        let center = AnsweringCenter(answer: .authorized)
        let allowed = await AssistantSetupReminder.turnOn(center: center, defaults: defaults)
        #expect(allowed)
        #expect(ArrivalReminder.isEnabled(defaults))
        #expect(FrontDeskEmailReminder.isEnabled(defaults))
    }

    // MARK: - #24 Refused in setup

    @Test("Turn On asks once and reads the answer: refused means notifications are off")
    func refusedIsRead() async {
        let center = AnsweringCenter(answer: .denied)
        let allowed = await AssistantSetupReminder.turnOn(center: center, defaults: defaults)
        #expect(center.asks == 1)
        #expect(!allowed)
    }

    @Test("Turn On doesn't ask again once she has answered, and reads that answer")
    func answeredBefore() async {
        let center = AnsweringCenter(answer: .denied, status: .denied)
        let allowed = await AssistantSetupReminder.turnOn(center: center, defaults: defaults)
        #expect(center.asks == 0)
        #expect(!allowed)

        let allowedCenter = AnsweringCenter(answer: .authorized, status: .provisional)
        #expect(await AssistantSetupReminder.turnOn(center: allowedCenter, defaults: defaults))
        #expect(allowedCenter.asks == 0)
    }

    @Test("All Set says Notifications off when they're refused, the time when allowed, Off when turned off")
    func summaryLine() {
        let minutes = 8 * 60 + 15
        let time = FrontDeskEmailReminder.timeString(minutes)
        #expect(AssistantSetupReminder.summary(reminderOn: true, minutes: minutes, notificationsOff: true)
            == "Notifications off")
        #expect(AssistantSetupReminder.summary(reminderOn: true, minutes: minutes, notificationsOff: false) == time)
        #expect(AssistantSetupReminder.summary(reminderOn: false, minutes: minutes, notificationsOff: true) == "Off")
        #expect(AssistantSetupReminder.summary(reminderOn: false, minutes: minutes, notificationsOff: false) == "Off")
    }

    @Test("Only a refusal counts as off: allowed, quiet or not asked yet don't")
    func whatCountsAsOff() {
        #expect(AssistantSetupReminder.notificationsOff(.denied))
        #expect(!AssistantSetupReminder.notificationsOff(.authorized))
        #expect(!AssistantSetupReminder.notificationsOff(.provisional))
        #expect(!AssistantSetupReminder.notificationsOff(.ephemeral))
        #expect(!AssistantSetupReminder.notificationsOff(.notDetermined))
    }

    // MARK: - #25 iCloud wording

    @Test("An iCloud status CloudKit couldn't tell still reads as checking, not signed in")
    func undeterminedIsChecking() {
        #expect(AssistantICloudPage.isChecking(nil))
        #expect(AssistantICloudPage.isChecking(.couldNotDetermine))
        #expect(!AssistantICloudPage.isChecking(.available))
    }

    // #25's one name sheet: `AssistantOnboardingFlowTests` (one rule, on the tabs).
}

/// Answers the permission question the way it's told, and from then on
/// reports that answer, as iOS does.
private final class AnsweringCenter: ReminderCenter {
    private let answer: UNAuthorizationStatus
    private var status: UNAuthorizationStatus
    private(set) var asks = 0

    init(answer: UNAuthorizationStatus, status: UNAuthorizationStatus = .notDetermined) {
        self.answer = answer
        self.status = status
    }

    func authorizationStatus() async -> UNAuthorizationStatus { status }

    func requestAuthorization() async -> Bool {
        asks += 1
        status = answer
        return answer == .authorized
    }

    func pendingRequests() async -> [UNNotificationRequest] { [] }

    func removePendingRequests(withIdentifiers identifiers: [String]) {}

    func add(_ request: UNNotificationRequest) async throws {}
}

// Review (d) of the 2026-10-20 onboarding fixes: Not Now still led to the
// notification question through early pickups, and turned the front-desk
// reminder off for good; two name sheets could still be asked for at once
// (an Apple Account change during setup, and the attendance screen's own),
// and a saved name was set only after the sheet went, so it could show
// again; a relaunch went back to Welcome; and the refusal named the app by
// a name Settings doesn't use.
@Suite("Assistant onboarding: after Not Now, the name sheet and relaunch")
@MainActor
struct AssistantOnboardingFlowTests {

    private let defaults = AssistantTestSupport.makeDefaults()

    // MARK: - #1 Not Now asks nothing

    @Test("After Not Now, a pickup on the roll doesn't ask about notifications")
    func notNowAsksNothing() async throws {
        let context = try AssistantTestSupport.makeStack().viewContext
        try pickupTomorrow(in: context)
        AssistantSetupReminder.decline(defaults)
        let center = FakeReminderCenter()
        center.status = .notDetermined

        await ArrivalReminderFollower.askPermission(
            in: context, setupDone: true, isSample: false, center: center, defaults: defaults
        )

        #expect(center.authorizationRequests == 0)
    }

    @Test("Once she turns a reminder on herself, the question is asked again")
    func turningOnAsksAgain() async throws {
        let context = try AssistantTestSupport.makeStack().viewContext
        try pickupTomorrow(in: context)
        AssistantSetupReminder.decline(defaults)
        AssistantSetupReminder.turnedOn(.pickup, defaults: defaults)
        let center = FakeReminderCenter()
        center.status = .notDetermined

        await ArrivalReminderFollower.askPermission(
            in: context, setupDone: true, isSample: false, center: center, defaults: defaults
        )

        // The pickup's question, and any other reminder's that's on here.
        #expect(center.authorizationRequests > 0)
        #expect(!AssistantSetupReminder.declinedInSetup(defaults))
    }

    // MARK: - #6 The front-desk reminder comes back

    @Test("Turning the arrival reminder back on after Not Now brings the front-desk one back")
    func arrivalBringsFrontDeskBack() {
        AssistantSetupReminder.decline(defaults)
        defaults.set(true, forKey: ArrivalReminder.enabledKey)
        AssistantSetupReminder.turnedOn(.arrival, defaults: defaults)
        #expect(FrontDeskEmailReminder.isEnabled(defaults))
    }

    @Test("A front-desk reminder she turned off herself stays off when the arrival one goes on")
    func ownChoiceStays() {
        defaults.set(false, forKey: FrontDeskEmailReminder.enabledKey)
        AssistantSetupReminder.turnedOn(.arrival, defaults: defaults)
        #expect(!FrontDeskEmailReminder.isEnabled(defaults))
    }

    @Test("All Set's front-desk line: when it comes, Off, or Notifications off")
    func frontDeskLine() {
        #expect(AssistantSetupReminder.frontDeskSummary(
            on: true, leadMinutes: 10, dueAt: "9:00 AM", notificationsOff: false
        ) == "10 min before 9:00 AM")
        #expect(AssistantSetupReminder.frontDeskSummary(
            on: false, leadMinutes: 10, dueAt: "9:00 AM", notificationsOff: true
        ) == "Off")
        #expect(AssistantSetupReminder.frontDeskSummary(
            on: true, leadMinutes: 10, dueAt: "9:00 AM", notificationsOff: true
        ) == "Notifications off")
    }

    // MARK: - #7 Wording

    @Test("The refusal names no app name Settings doesn't show")
    func refusalWording() {
        #expect(AssistantSetupReminder.refusedLine == "Notifications are off for this app. Turn them on in Settings.")
    }

    // MARK: - #2, #8 One name sheet

    @Test("An Apple Account change during setup asks once, after setup, and only if setup didn't get her name")
    func accountChangeDuringSetup() {
        // Setup up: nothing else asks.
        #expect(!AssistantFirstRun.asksForName(
            setupShowing: true, setupDone: false, isSample: false, hasName: false))
        // Setup over without a name: the one sheet asks.
        #expect(AssistantFirstRun.asksForName(
            setupShowing: false, setupDone: true, isSample: false, hasName: false))
        // Setup over with her name: nothing to ask, whatever the account change said.
        #expect(!AssistantFirstRun.asksForName(
            setupShowing: false, setupDone: true, isSample: false, hasName: true))
    }

    @Test("A missing name after setup is asked by the same one sheet, never over the sample")
    func missingNameAfterSetup() {
        #expect(AssistantFirstRun.asksForName(
            setupShowing: false, setupDone: true, isSample: false, hasName: false))
        #expect(!AssistantFirstRun.asksForName(
            setupShowing: false, setupDone: true, isSample: true, hasName: false))
        // Before setup's cover is up, setup is what asks.
        #expect(!AssistantFirstRun.asksForName(
            setupShowing: false, setupDone: false, isSample: false, hasName: false))
    }

    // MARK: - #5 Relaunch

    @Test("A relaunch after reaching the invitation opens on it; a swap within the launch keeps the page")
    func relaunchPage() {
        typealias Page = AssistantOnboardingView.Page
        #expect(AssistantOnboardingView.startPage(restored: .welcome, introSeen: true, firstThisLaunch: true)
            == Page.invitation)
        #expect(AssistantOnboardingView.startPage(restored: .iCloud, introSeen: true, firstThisLaunch: false)
            == Page.iCloud)
        #expect(AssistantOnboardingView.startPage(restored: .practice, introSeen: false, firstThisLaunch: true)
            == Page.practice)
    }

    private func pickupTomorrow(in context: NSManagedObjectContext) throws {
        let today = Calendar.current.startOfDay(for: Date())
        let tomorrow = try #require(Calendar.current.date(byAdding: .day, value: 1, to: today))
        let maya = AssistantTestSupport.student("Maya", "Stone", in: context)
        let store = CDAttendanceStore(context: context, role: .assistant)
        let record = try #require(try store.ensureRecord(for: maya, on: tomorrow))
        store.updateLeavesAt(record, to: tomorrow.addingTimeInterval(13.5 * 3_600))
        #expect(context.safeSave())
        #expect(!EarlyPickupReminder.pendingPickups(in: context).isEmpty)
    }
}

extension AssistantIdentitySuites {

    // #4: the name sheet's Save set her name in a task and went at once, so
    // for a moment there was still no name and the sheet could come back.
    @Suite("Assistant name sheet saves before it goes")
    @MainActor
    struct AssistantNameCommitTests {

        @Test("Saving sets her name at once, so the one name sheet stops asking before it goes")
        func nameIsSetAtOnce() async {
            await AssistantRestockTestSupport.asIdentity(nil, named: nil) {
                let kept = NSUbiquitousKeyValueStore.default.string(forKey: "Assistant.displayName")
                defer { NSUbiquitousKeyValueStore.default.set(kept, forKey: "Assistant.displayName") }

                let write = AssistantNameSheet.commit("Bea", in: nil)
                let hasName = ClassroomIdentity.displayName != nil
                #expect(ClassroomIdentity.displayName == "Bea")
                #expect(!AssistantFirstRun.asksForName(
                    setupShowing: false, setupDone: true, isSample: false, hasName: hasName))
                await write.value
            }
        }
    }
}
