// swiftlint:disable file_length
import OSLog
import SwiftUI
import CoreData

#if ENABLE_FOUNDATION_MODELS && canImport(FoundationModels)
import FoundationModels
#endif

// Delegates to:
// - MeetingPersistenceService: UserDefaults/SwiftData coordination
// - MeetingSummaryGenerator: AI summary generation
// - MeetingWorkSnapshotHelper: Work statistics computation

// swiftlint:disable:next type_body_length
struct StudentMeetingsTab: View {
    static let logger = Logger.students

    let student: CDStudent

    // MARK: - Environment & Data
    @Environment(\.managedObjectContext) var viewContext
    @Environment(\.dependencies) var dependencies

    /// Her work and lessons since her last meeting, read for her alone
    /// (`MeetingWorkSnapshotHelper.snapshot(for:)`) once per change, not on
    /// every redraw. The tab used to fetch every work row and every
    /// presentation in the notebook, and work out her work lists up to a
    /// dozen times a redraw, a letter typed in a box included.
    @State var snapshot = MeetingWorkSnapshotHelper.StudentSnapshot()

    // Meetings for this student only — scoped at the fetch level in init.
    @FetchRequest private var meetingItemsRaw: FetchedResults<CDStudentMeeting>

    // Query meeting templates to get active template for placeholders
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \CDMeetingTemplate.sortOrder, ascending: true)])
    var meetingTemplates: FetchedResults<CDMeetingTemplate>

    init(student: CDStudent) {
        self.student = student
        // Scope the meetings fetch to this student instead of fetching every
        // meeting in the classroom and filtering in memory on each render.
        let studentIDString = student.id?.uuidString ?? ""
        _meetingItemsRaw = FetchRequest(
            sortDescriptors: [NSSortDescriptor(keyPath: \CDStudentMeeting.date, ascending: false)],
            predicate: NSPredicate(format: "studentID == %@", studentIDString)
        )
    }

    // Already scoped to this student at the fetch level (see init).
    var meetingItems: [CDStudentMeeting] { Array(meetingItemsRaw) }

    // The built-in meeting template, for placeholder prompts
    private var activeTemplate: CDMeetingTemplate? {
        BuiltInTemplateSeeder.meetingTemplate(from: meetingTemplates)
    }

    // Template placeholder prompts (with fallbacks)
    private var reflectionPlaceholder: String {
        activeTemplate?.reflectionPrompt ?? "What went well? What was hard?"
    }

    private var focusPlaceholder: String {
        activeTemplate?.focusPrompt ?? "1-3 priorities..."
    }

    private var requestsPlaceholder: String {
        activeTemplate?.requestsPrompt ?? "Lessons the student wants..."
    }

    private var guideNotesPlaceholder: String {
        activeTemplate?.guideNotesPrompt ?? "Observations only..."
    }

    // MARK: - Local State for current meeting (persisted via UserDefaults per student)
    @State private var isCompleted: Bool = false
    @State private var reflectionText: String = ""
    @State private var focusText: String = ""
    @State private var requestsText: String = ""
    @State private var guideNotesText: String = ""
    /// The draft's "next meeting" date, which only the Meetings workflow's
    /// chips set now: read and written back unchanged, never shown here.
    @State private var nextMeetingDate: Date?
    /// The fields as the tab last read or wrote them, so a save writes only
    /// what was changed here (bug hunt 2026-10-10 review).
    @State private var syncedData = MeetingPersistenceService.CurrentMeetingData()

    /// Clear asks first, naming the work that goes back (bug hunt 2026-10-10, #14).
    @State private var isConfirmingClear = false
    @State private var clearMessage = ""

    @State var expandedHistoryIDs: Set<UUID> = []
    @State var meetingSummaries: [UUID: String] = [:]
    @State var aiGeneratedSummaries: Set<UUID> = []
    @State var generatingSummaries: Set<UUID> = []

    // Editing sheet state
    @State var editingMeeting: CDStudentMeeting?
    @State var editDate: Date = Date()
    @State var editCompleted: Bool = false
    @State var editReflection: String = ""
    @State var editFocus: String = ""
    @State var editRequests: String = ""
    @State var editGuideNotes: String = ""

    // Work detail sheet
    @State var selectedWorkID: UUID?

    // Meeting insights state
    @State var meetingInsights: MeetingInsightsResult?
    @State var isGeneratingInsights: Bool = false
    @State var insightsTimeframeDays: Int = 30
    @State var insightsError: String?

    // Work snapshot settings
    @SyncedAppStorage("WorkAge.overdueDays") private var workOverdueDays: Int = 14

    private var todayString: String {
        DateFormatter.localizedString(from: Date(), dateStyle: .medium, timeStyle: .none)
    }

    // MARK: - Computed helpers for contracts and lessons (delegated to MeetingWorkSnapshotHelper)

    /// The workspace's lesson catalog by ID (first row wins on CloudKit duplicates).
    var lessonsByID: [UUID: CDLesson] { dependencies.lessonCatalog.byID }

    var openWorkModelsForStudent: [CDWorkModel] { snapshot.stats.open }
    var overdueWorkModelsForStudent: [CDWorkModel] { snapshot.stats.overdue }
    var recentCompletedWorkModelsForStudent: [CDWorkModel] { snapshot.stats.recentCompleted }

    var openWorkCountText: String {
        openWorkModelsForStudent.isEmpty ? "\u{2014}" : "\(openWorkModelsForStudent.count)"
    }
    var overdueWorkCountText: String {
        overdueWorkModelsForStudent.isEmpty ? "\u{2014}" : "\(overdueWorkModelsForStudent.count)"
    }
    var recentlyCompletedWorkCountText: String {
        recentCompletedWorkModelsForStudent.isEmpty
            ? "\u{2014}" : "\(recentCompletedWorkModelsForStudent.count)"
    }

    // MARK: - Lessons since last meeting (delegated to MeetingWorkSnapshotHelper)

    var lastMeetingDate: Date? {
        meetingItems.first?.date
    }

    var lessonsSinceLastMeetingForStudent: [CDLessonAssignment] { snapshot.lessonsSince }

    /// Reads her snapshot again.
    func reloadSnapshot() {
        guard let studentID = student.id else {
            snapshot = MeetingWorkSnapshotHelper.StudentSnapshot()
            return
        }
        snapshot = MeetingWorkSnapshotHelper.snapshot(
            for: studentID, lastMeetingDate: lastMeetingDate, workOverdueDays: workOverdueDays, in: viewContext
        )
    }

    /// What the snapshot reads besides the store.
    private struct SnapshotKey: Hashable {
        let lastMeetingDate: Date?
        let workOverdueDays: Int
    }

    private var bodyContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            card {
                MeetingRhythmCard(
                    student: student,
                    lastHeld: meetingItems.filter(\.completed).compactMap(\.date).max()
                )
            }
            activeWorkSnapshotSection
            lessonsSinceLastMeetingSection
            historySection
            meetingInsightsSection
            currentMeetingSection
        }
    }

    // MARK: - Body
    var body: some View {
        bodyWithSheets
    }

    private var bodyWithPersistence: some View {
        bodyContent
            .frame(maxWidth: .infinity, alignment: .leading)
            .onAppear(perform: handleOnAppear)
            .onChange(of: isCompleted) { _, _ in saveCurrentToDefaults() }
            .onChange(of: reflectionText) { _, _ in saveCurrentToDefaults() }
            .onChange(of: focusText) { _, _ in saveCurrentToDefaults() }
            .onChange(of: requestsText) { _, _ in saveCurrentToDefaults() }
            .onChange(of: guideNotesText) { _, _ in saveCurrentToDefaults() }
            .onChange(of: nextMeetingDate) { _, _ in saveCurrentToDefaults() }
            // Written from the Meetings window too: every edit here is saved
            // as it is typed, so reading the stored draft back loses nothing.
            .onReceive(NotificationCenter.default.publisher(for: .meetingDraftDidChange)) { notice in
                guard MeetingPersistenceService.studentID(of: notice) == student.id else { return }
                loadCurrentFromDefaults()
            }
    }

    private var bodyWithModifiers: some View {
        bodyWithPersistence
            .onChange(of: insightsTimeframeDays) { _, _ in meetingInsights = nil }
            .onChange(of: meetingItems.count) { _, _ in meetingInsights = nil }
            // On appear, and when her last meeting or the Work Age setting moves.
            .task(id: SnapshotKey(lastMeetingDate: lastMeetingDate, workOverdueDays: workOverdueDays)) {
                reloadSnapshot()
            }
            // Her work or a lesson given, changed anywhere.
            .onPresentationDataChangeWhenVisible(
                of: ["WorkModel", "WorkParticipantEntity", "LessonAssignment"], in: viewContext
            ) {
                reloadSnapshot()
            }
            // "Recently completed" and "stuck" count days back from today.
            .onCalendarDayChange { reloadSnapshot() }
    }

    private var bodyWithSheets: some View {
        bodyWithModifiers
            .sheet(item: $editingMeeting) { meeting in editMeetingSheet(meeting) }
            .sheet(item: workSheetBinding) { wrapper in
                WorkDetailView(workID: wrapper.id) { selectedWorkID = nil }
            }
            .confirmationDialog("Clear this meeting?", isPresented: $isConfirmingClear, titleVisibility: .visible) {
                Button("Clear Meeting", role: .destructive) { discardCurrent() }
            } message: {
                Text(clearMessage)
            }
    }

    private var workSheetBinding: Binding<WorkIDWrapper?> {
        Binding(
            get: { selectedWorkID.map { WorkIDWrapper(id: $0) } },
            set: { selectedWorkID = $0?.id }
        )
    }

    private func handleOnAppear() {
        loadCurrentFromDefaults()
        migrateHistoryIfNeeded()
    }

    @ViewBuilder
    private func editMeetingSheet(_ meeting: CDStudentMeeting) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit Meeting").font(.headline)
            DatePicker("Date", selection: $editDate, displayedComponents: .date)
            Toggle("Completed", isOn: $editCompleted)
            TextField("Reflection", text: $editReflection, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...4)
            TextField("Focus", text: $editFocus, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...4)
            TextField("Requests", text: $editRequests, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...4)
            TextField("Guide notes", text: $editGuideNotes, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...4)
            HStack {
                Spacer()
                Button("Cancel") { editingMeeting = nil }
                Button("Save") {
                    meeting.date = editDate
                    meeting.completed = editCompleted
                    meeting.reflection = editReflection
                    meeting.focus = editFocus
                    meeting.requests = editRequests
                    meeting.guideNotes = editGuideNotes
                    viewContext.safeSave()
                    editingMeeting = nil
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
#if os(macOS)
        .frame(minWidth: 420)
#endif
    }

    // MARK: - Sections

    private var currentMeetingSection: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "person.2")
                        .foregroundStyle(.secondary)
                    Text("Weekly Meeting")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Spacer()
                    Button {
                        saveCurrentToHistory()
                    } label: {
                        Label("Save to History", systemImage: "tray.and.arrow.down.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(isCurrentEmpty)
                }

                HStack(alignment: .center) {
                    Label(todayString, systemImage: "calendar")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Toggle("Completed", isOn: $isCompleted)
                        .toggleStyle(.switch)
                        .labelsHidden()
                    Text("Completed")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                textArea(title: "Student reflection", text: $reflectionText, placeholder: reflectionPlaceholder)
                textArea(title: "Focus for this week", text: $focusText, placeholder: focusPlaceholder)
                textArea(title: "Lesson requests", text: $requestsText, placeholder: requestsPlaceholder)
                textArea(title: "Guide notes (private)", text: $guideNotesText, placeholder: guideNotesPlaceholder)

                HStack {
                    Spacer()
                    Button("Clear") {
                        confirmClear()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    // MARK: - Helpers for Work display

    func workRowLine(_ work: CDWorkModel, showCompletedDate: Bool = false) -> some View {
        HStack(spacing: 6) {
            BulletPointRow(text: workDisplayTitle(work))
            if showCompletedDate, let date = work.completedAt {
                Text("\u{2022}").foregroundStyle(.secondary)
                Text(DateFormatters.mediumDate.string(from: date))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    func workDisplayTitle(_ work: CDWorkModel) -> String {
        let title = work.title.trimmed()
        if !title.isEmpty { return title }
        return lessonsByID[uuidString: work.lessonID]?.name ?? "Lesson"
    }

    // MARK: - Helper for sheet binding

    struct WorkIDWrapper: Identifiable {
        let id: UUID
    }

    func lessonRowLine(_ la: CDLessonAssignment) -> some View {
        HStack(spacing: 6) {
            BulletPointRow(text: lessonDisplayName(la), icon: "book.fill", iconSize: 8)
            if let presentedAt = la.presentedAt {
                Text("\u{2022}").foregroundStyle(.secondary)
                Text(DateFormatters.mediumDate.string(from: presentedAt))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if la.isPresented {
                Text("\u{2022} Presented")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func lessonDisplayName(_ la: CDLessonAssignment) -> String {
        la.lesson?.name ?? lessonsByID[uuidString: la.lessonID]?.name ?? "Lesson"
    }

    // MARK: - Persistence (delegated to MeetingPersistenceService)

    private var isCurrentEmpty: Bool {
        currentMeetingData.isEmpty
    }

    private var currentMeetingData: MeetingPersistenceService.CurrentMeetingData {
        MeetingPersistenceService.CurrentMeetingData(
            isCompleted: isCompleted,
            reflectionText: reflectionText,
            focusText: focusText,
            requestsText: requestsText,
            guideNotesText: guideNotesText,
            nextMeetingDate: nextMeetingDate
        )
    }

    private func loadCurrentFromDefaults() {
        guard let studentID = student.id else { return }
        let data = MeetingPersistenceService.loadCurrent(studentID: studentID)
        isCompleted = data.isCompleted
        reflectionText = data.reflectionText
        focusText = data.focusText
        requestsText = data.requestsText
        guideNotesText = data.guideNotesText
        nextMeetingDate = data.nextMeetingDate
        syncedData = MeetingPersistenceService.CurrentMeetingData(
            isCompleted: data.isCompleted,
            reflectionText: data.reflectionText,
            focusText: data.focusText,
            requestsText: data.requestsText,
            guideNotesText: data.guideNotesText,
            nextMeetingDate: data.nextMeetingDate
        )
    }

    private func saveCurrentToDefaults() {
        guard let studentID = student.id else { return }
        let current = currentMeetingData
        guard current != syncedData else { return }
        MeetingPersistenceService.saveTabFields(studentID: studentID, data: current, base: syncedData)
        syncedData = current
    }

    /// Clear asks first, as the workflow's Clear Meeting does, naming the
    /// work that goes back to how it was before the meeting.
    private func confirmClear() {
        let stored = student.id.map { MeetingPersistenceService.loadCurrent(studentID: $0) } ?? .init()
        clearMessage = MeetingLessonDecisions.clearConfirmation(
            studentName: student.shortName, draft: stored, context: viewContext
        )
        isConfirmingClear = true
    }

    /// Clear: work the Meetings workflow decided as Re-present or Ready for
    /// Next was closed on the tap and waits in the draft to be planned, so it
    /// goes back as it was before the meeting, the way the workflow's Clear
    /// Meeting does, before the draft goes (bug hunt 2026-10-09, #8). When it
    /// can't be put back, the meeting stays, receipts and all, for another
    /// try (bug hunt 2026-10-10, #12).
    private func discardCurrent() {
        if let studentID = student.id {
            let stored = MeetingPersistenceService.loadCurrent(studentID: studentID)
            guard MeetingLessonDecisions.takeBack(stored, context: viewContext) else { return }
        }
        clearCurrent()
    }

    private func clearCurrent() {
        isCompleted = false
        reflectionText = ""
        focusText = ""
        requestsText = ""
        guideNotesText = ""
        nextMeetingDate = nil
        syncedData = MeetingPersistenceService.CurrentMeetingData()
        guard let studentID = student.id else { return }
        MeetingPersistenceService.clearCurrent(studentID: studentID)
    }

    private func migrateHistoryIfNeeded() {
        guard let studentID = student.id else { return }
        MeetingPersistenceService.migrateHistoryIfNeeded(
            studentID: studentID,
            existingMeetings: meetingItems,
            context: viewContext
        )
    }

    /// Files the tab's fields as a history entry, with the workflow's
    /// Re-present and Ready for Next decisions planned the way Complete plans
    /// them (bug hunt 2026-10-09, #8).
    private func saveCurrentToHistory() {
        guard let studentID = student.id else { return }
        if MeetingLessonDecisions.saveTabMeeting(
            studentID: studentID,
            tabData: currentMeetingData,
            context: viewContext
        ) {
            // No booking from here: her rhythm says when she is next due
            // (plan "Meeting rhythm and work chart", the cut). A date the
            // Meetings workflow's own chips set stays its to book on Complete.
            clearCurrent()
        }
    }

    func beginEdit(_ item: CDStudentMeeting) {
        editDate = item.date ?? Date()
        editCompleted = item.completed
        editReflection = item.reflection
        editFocus = item.focus
        editRequests = item.requests
        editGuideNotes = item.guideNotes
        editingMeeting = item
    }

    func delete(_ item: CDStudentMeeting) {
        viewContext.delete(item)
        viewContext.safeSave()
    }

    // MARK: - UI Helpers

    func rowLine(label: String, value: String) -> some View {
        LabelValueRow(label: label, value: value)
    }

    private func textArea(title: String, text: Binding<String>, placeholder: String) -> some View {
        PlaceholderTextArea(title: title, text: text, placeholder: placeholder)
    }

    func historyDetailLine(title: String, text: String) -> some View {
        DetailLine(title: title, text: text)
    }

    func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        CardContainer(content: content)
    }

}

// The `#Preview` closure is expanded and type-checked in every compiler job
// for the module; a private view is checked once, in this file's job.
private struct StudentMeetingsTabPreview: View {
    var body: some View {
        let stack = CoreDataStack.preview
        let ctx = stack.viewContext
        let student = CDStudent(context: ctx)
        student.firstName = "Alan"
        student.lastName = "Turing"
        student.birthday = Date(timeIntervalSince1970: 0)
        student.level = .upper

        return StudentMeetingsTab(student: student)
            .previewEnvironment(using: stack)
            .padding()
    }
}

#Preview {
    StudentMeetingsTabPreview()
}
