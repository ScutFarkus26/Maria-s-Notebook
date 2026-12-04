import SwiftUI
import CloudKit
import CoreData
import UserNotifications

/// The Assistant's one settings screen, Settings, behind the gear button on
/// every tab (called Classroom until 2026-12-04): her name, her ParentLocker
/// sign-in (once the guide picks ParentLocker), the arrival, front-desk and
/// pickup-time reminders, how the grid looks (name order, levels, background,
/// bells), Help (what the tiles mean, the app's log (`+Log`), whose class
/// this is and its code), and the way out. One line under each section.
///
/// The guide's name comes from the share's owner identity at display time.
/// Apple's terms allow showing it to participants but never storing it, and
/// iOS 26+ hands it over only with the extended-share-access entitlement;
/// without either it reads "Your guide".
struct AssistantClassroomSheet: View {
    @Environment(AssistantBootstrapper.self) private var bootstrapper
    @Environment(\.dismiss) private var dismiss

    /// Where `ClassroomIdentity.displayName` is kept, watched so "Your name"
    /// follows a name restored from iCloud, or cleared for another Apple
    /// Account, while the sheet is up; it was copied once when the sheet was
    /// made (hunt 2026-11-03 #34).
    @AppStorage(UserDefaultsKeys.classroomIdentityDisplayName) var storedName: String?
    /// The settings and membership the sheet shows, read when it opens and
    /// after each change in the store (`followStore`). Nil until then, when
    /// they're read as the sheet draws (`+Facts`).
    @State var readFacts: AssistantClassroomFacts?
    @State private var showingNameSheet = false
    @State private var confirmingLeave = false
    /// Marks still on their way when she tapped Leave: asks Wait or Leave Anyway.
    @State private var unsentBeforeLeave: AssistantBootstrapper.UnsentMarks?
    @State private var isLeaving = false
    @State private var isSendingFirst = false
    @State private var leaveError: String?
    @State private var leaveNote: String?
    @AppStorage(ArrivalReminder.enabledKey) private var reminderOn = true
    @AppStorage(ArrivalReminder.timeKey) private var reminderMinutes = ArrivalReminder.defaultMinutes
    @AppStorage(FrontDeskEmailReminder.enabledKey) private var frontDeskOn = FrontDeskEmailReminder.isOnByDefault
    @AppStorage(FrontDeskEmailReminder.leadKey) private var frontDeskLead = FrontDeskEmailReminder.defaultLeadMinutes
    @AppStorage(EarlyPickupReminder.enabledKey) private var pickupOn = true
    @State private var notificationsDenied = false
    @AppStorage(AttendanceBells.enabledKey) private var bellsOn = false
    @AppStorage(AssistantGridOrder.key) private var gridOrderRaw = AssistantGridOrder.across.rawValue
    @AppStorage(AssistantLevelGroups.key) private var groupsByLevel = false
    @AppStorage(AssistantWallpaper.key) private var wallpaperRaw = AssistantWallpaper.standard.rawValue

    var body: some View {
        NavigationStack {
            // Your name, ParentLocker, Reminders, Look, Help, then the way out
            // (Assistant audit 2026-12-04, item 9).
            Form {
                nameSection
                if let sync = bootstrapper.parentLockerForScreens, facts.sending.sendsToParentLocker {
                    AssistantParentLockerSection(sync: sync)
                }
                reminderSection
                lookSection
                helpSection
                if AssistantSampleClass.isChosen {
                    sampleSection
                } else if bootstrapper.sharingService != nil, !AssistantSampleClass.isActive {
                    leaveSection
                }
            }
            .task(id: bootstrapper.coreDataStack.map(ObjectIdentifier.init)) {
                await followStore(in: bootstrapper.coreDataStack?.viewContext)
            }
            .navigationTitle(Self.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showingNameSheet) {
                AssistantNameSheet()
            }
            .confirmationDialog(
                "Leave this classroom?",
                isPresented: $confirmingLeave,
                titleVisibility: .visible
            ) {
                Button("Leave Classroom", role: .destructive) {
                    Task { await leave() }
                }
            } message: {
                Text("This takes the class off this iPhone. The attendance you've taken stays with your guide. "
                    + "To come back, open your guide's invitation again.")
            }
            .confirmationDialog(
                "Some marks haven't been sent",
                isPresented: Binding(
                    get: { unsentBeforeLeave != nil },
                    set: { if !$0 { unsentBeforeLeave = nil } }
                ),
                titleVisibility: .visible,
                presenting: unsentBeforeLeave
            ) { _ in
                Button("Wait") {
                    Task { await sendFirst() }
                }
                Button("Leave Anyway", role: .destructive) {
                    Task { await leave() }
                }
            } message: { unsent in
                Text(unsent.message)
            }
        }
        // The tabs hold their name sheet back meanwhile: it can't show over
        // this one, and was never asked for again (hunt 2026-11-03 #34).
        .onAppear { NotificationCenter.default.post(name: .assistantClassroomSheet, object: true) }
        .onDisappear { NotificationCenter.default.post(name: .assistantClassroomSheet, object: false) }
    }

    // MARK: - Sections

    private var nameSection: some View {
        Section {
            Button {
                showingNameSheet = true
            } label: {
                LabeledContent("Your name", value: displayName ?? "Not set")
            }
            .foregroundStyle(.primary)
        } footer: {
            Text("Your guide sees this name next to each child you mark.")
        }
    }

    /// How the grid looks on this iPhone: name order, levels, the
    /// background and the bells, in one group.
    private var lookSection: some View {
        Section {
            Picker("Name order", selection: $gridOrderRaw) {
                ForEach(AssistantGridOrder.allCases) { order in
                    Text(order.title).tag(order.rawValue)
                }
            }
            Toggle("Group by Level", isOn: $groupsByLevel)
            backgroundRow
            Toggle("Bells", isOn: $bellsOn)
                .onChange(of: bellsOn) { _, isOn in
                    if isOn { AttendanceBells.shared.play(.here(count: 1)) }
                }
        } header: {
            Text("Look")
        } footer: {
            Text(Self.lookFooter)
        }
    }

    private var backgroundRow: some View {
        NavigationLink {
            AssistantWallpaperPicker()
        } label: {
            let wallpaper = AssistantWallpaper.resolved(wallpaperRaw)
            LabeledContent("Background") {
                HStack(spacing: 8) {
                    Text(wallpaper.title)
                    Color.clear
                        .frame(width: 22, height: 22)
                        .background {
                            AssistantBackdrop(isToday: true, isLate: false, hereFraction: 0.6, wallpaper: wallpaper)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                        }
                        .accessibilityHidden(true)
                }
            }
        }
    }

    private var reminderSection: some View {
        Section {
            Toggle("Arrival reminder", isOn: $reminderOn)
            if reminderOn {
                DatePicker(
                    "Time", selection: ArrivalReminder.timeOfDay($reminderMinutes), displayedComponents: .hourAndMinute
                )
            }
            if let dueAt = facts.sending.dueAt {
                Toggle(
                    facts.sending.sendsToParentLocker ? "ParentLocker reminder" : "Front desk email reminder",
                    isOn: $frontDeskOn
                )
                if frontDeskOn {
                    Picker("Remind me", selection: $frontDeskLead) {
                        ForEach(FrontDeskEmailReminder.leadChoices, id: \.self) { minutes in
                            Text("\(minutes) min before \(dueAt)").tag(minutes)
                        }
                    }
                }
            }
            EarlyPickupReminderRows(context: bootstrapper.coreDataStack?.viewContext)
        } footer: {
            if (reminderOn || frontDeskOn || pickupOn) && notificationsDenied {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Notifications are off for this app.")
                    Button("Turn On in Settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }
            } else {
                Text(Self.reminderFooter)
            }
        }
        .task(id: "\(reminderOn)|\(reminderMinutes)|\(frontDeskOn)|\(frontDeskLead)") {
            await applyReminderSetting()
        }
    }

    // MARK: - Words (one line per footer, Assistant audit 2026-12-04, item 9)

    static let title = "Settings"
    static let buttonImage = "gearshape"
    /// The gear button's hint, the same on every tab.
    static let buttonHint = "Your name, ParentLocker, reminders, how the grid looks, help, and leaving the class"
    static let reminderFooter = "Reminders come on school days, only while something is still to do."
    static let lookFooter = "These only change this iPhone."
    static let helpFooter = "If marks aren't sending, share the app's log with your guide."

    private var frontDeskIsSetUp: Bool { facts.sending.dueAt != nil }

    private func applyReminderSetting() async {
        // The sample class schedules nothing, so it doesn't ask either.
        if AssistantSampleClass.isActive { return }
        if reminderOn { await ArrivalReminder.requestPermissionIfNeeded() }
        if frontDeskOn, frontDeskIsSetUp { _ = await FrontDeskEmailReminder.requestPermission() }
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        notificationsDenied = status == .denied
        if let context = bootstrapper.coreDataStack?.viewContext {
            await ArrivalReminder.reschedule(in: context)
            await FrontDeskEmailReminder.reschedule(in: context)
        }
    }

    // MARK: - Values

    private var guideName: String { bootstrapper.guideNameToShow ?? "Your guide" }

    private var facts: AssistantClassroomFacts {
        readFacts ?? AssistantClassroomFacts(in: bootstrapper.coreDataStack?.viewContext)
    }
}

// MARK: - Leaving

extension AssistantClassroomSheet {

    /// The sample class opened from the join screen: the way back to joining.
    private var sampleSection: some View {
        Section {
            Button("Leave Sample Class") {
                dismiss()
                bootstrapper.leaveSampleClass()
            }
        } footer: {
            Text("This is a sample class with made-up names. Your marks stay on this iPhone "
                + "for today and go nowhere else. To take real attendance, open your guide's invitation.")
        }
    }

    private var leaveSection: some View {
        Section {
            Button("Leave Classroom", role: .destructive, action: startLeave)
                .disabled(isLeaving || isSendingFirst)
            if isSendingFirst {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Sending your marks…").foregroundStyle(.secondary)
                }
            }
        } footer: {
            if let leaveError {
                Text(leaveError).foregroundStyle(.red)
            } else if let leaveNote {
                Text(leaveNote)
            }
        }
    }

    /// Leave purges the class at once, so marks still on their way are lost:
    /// with any, she's asked to wait first.
    private func startLeave() {
        leaveError = nil
        leaveNote = nil
        if let unsent = bootstrapper.unsentMarks() {
            unsentBeforeLeave = unsent
        } else {
            confirmingLeave = true
        }
    }

    /// Wait: tries to send them, then says how it went. Leave stays hers to tap.
    private func sendFirst() async {
        isSendingFirst = true
        let stillUnsent = await bootstrapper.sendUnsentMarks()
        isSendingFirst = false
        leaveNote = bootstrapper.noteAfterWait(stillUnsent: stillUnsent != nil)
    }

    private func leave() async {
        isLeaving = true
        leaveError = nil
        leaveNote = nil
        do {
            try await bootstrapper.leaveClassroom()
            dismiss()
        } catch {
            leaveError = Self.leaveMessage(for: error)
        }
        isLeaving = false
    }

    /// Leave's own reasons (the class hasn't finished arriving, several
    /// classes, the leave not saved) say what to do; a CloudKit failure gets
    /// the sharing wording. They all used to read "Check that this iPhone is
    /// online".
    static func leaveMessage(for error: Error) -> String {
        AppErrorMessages.sharingMessage(for: error, action: "leave the classroom")
    }
}

// MARK: - Help

extension AssistantClassroomSheet {

    /// What the tiles mean, the app's log for a morning marks won't send
    /// (`+Log`), and whose class this is, with its code folded away.
    var helpSection: some View {
        Section {
            NavigationLink("What the Tiles Mean") { AssistantTileKey() }
            logRow
            LabeledContent("Guide", value: guideName)
            if let joined = facts.joined {
                LabeledContent("Joined", value: joined.formatted(date: .abbreviated, time: .omitted))
            }
            if let classroomID = facts.classroomID {
                // Folded away: only for telling the guide which class this is.
                DisclosureGroup("Class code") {
                    Text(classroomID)
                        .monospaced()
                        .textSelection(.enabled)
                }
            }
        } header: {
            Text("Help")
        } footer: {
            Text(Self.helpFooter)
        }
    }
}
