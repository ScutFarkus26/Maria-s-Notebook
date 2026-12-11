import SwiftUI
import CoreData

/// The app once you've joined: Attendance and the class's Schedule (read
/// only). Restock was taken out on 2026-12-10.
struct AssistantTabs: View {
    let coreDataStack: CoreDataStack

    enum Choice: Hashable {
        case attendance
        case schedule
    }

    @Environment(AssistantBootstrapper.self) private var bootstrapper
    @State private var selection = AssistantScheduleTab.isRequestedAtLaunch ? Choice.schedule : .attendance
    /// The first run after joining: name, reminder, background and the rest.
    @State private var showingSetup = false
    @AppStorage(AssistantOnboarding.setupDoneKey) private var setupDone = false
    /// Where `ClassroomIdentity.displayName` is kept, watched so the name
    /// sheet goes the moment she has a name, and comes when she has none.
    @AppStorage(UserDefaultsKeys.classroomIdentityDisplayName) private var storedName: String?
    /// While the Classroom sheet is up the name sheet waits, as it does for
    /// setup: it can't show over that sheet. It used to try, fail, and not
    /// be asked for again once the sheet closed (hunt 2026-11-03 #34).
    @State private var classroomSheetUp = false

    var body: some View {
        TabView(selection: $selection) {
            Tab("Attendance", systemImage: "square.grid.2x2", value: Choice.attendance) {
                AssistantAttendanceView(coreDataStack: coreDataStack)
            }
            Tab("Schedule", systemImage: "calendar.day.timeline.left", value: Choice.schedule) {
                AssistantScheduleTab(coreDataStack: coreDataStack)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .assistantShowToday)) { _ in
            selection = .attendance
        }
        .modifier(ReminderSwitchesFollower())
        // The one place the first run asks anything (review (d), #2): setup on
        // the first run after joining, then one name sheet whenever a name is
        // missing in the real class, after an Apple Account change too
        // (`AssistantBootstrapper.readAccountAgain`). While setup is up the
        // sheet waits; a name given in setup answers it.
        .fullScreenCover(isPresented: $showingSetup) {
            AssistantSetupFlow { showingSetup = false }
        }
        .sheet(isPresented: askingForName) {
            AssistantNameSheet(isRequired: true)
        }
        .task {
            if AssistantOnboarding.needsSetup(isSample: AssistantSampleClass.isActive) { showingSetup = true }
        }
        .onChange(of: hasName) { _, has in
            if has, bootstrapper.askForNameAgain { bootstrapper.askForNameAgain = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: .assistantClassroomSheet)) { note in
            classroomSheetUp = note.object as? Bool ?? false
        }
    }

    private var hasName: Bool { storedName?.trimmed().isEmpty == false }

    /// Shows while `AssistantFirstRun.asksForName` says so. The sheet can't be
    /// put away without a name, and saving one sets it before the sheet goes
    /// (`AssistantNameSheet.commit`), so there's nothing to do on the way out.
    private var askingForName: Binding<Bool> {
        Binding(
            get: {
                !classroomSheetUp && AssistantFirstRun.asksForName(
                    setupShowing: showingSetup, setupDone: setupDone,
                    isSample: AssistantSampleClass.isActive, hasName: hasName
                )
            },
            set: { _ in }
        )
    }
}
