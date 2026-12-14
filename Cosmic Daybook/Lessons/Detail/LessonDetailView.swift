import OSLog
import SwiftUI
#if os(macOS)
import AppKit
import CoreData
#endif

/// A lesson's page, pages first (plan "Library essentials", Step 5; mockup
/// boards 1 and 7): where it sits in its strand with ‹ › steps, who it is
/// next for with Give, then its pages, and everything else folded below.
/// A note for you reads as a note: no Give, no records. Edit and Delete are
/// in the toolbar; Edit opens the form in place.
///
/// The library passes the lesson's `standing` and the step and Give
/// actions; the Mac lesson window and the Parsha pages pass none, and the
/// page shows the lesson without them.
///
/// The card saves its own edits through `SaveCoordinator`, so every host gets
/// the same Save; `onSave` is only told afterwards. The Mac window and the
/// Parsha pages once passed an empty `onSave` and their edits were never
/// saved (bug hunt 2026-10-10, #38).
struct LessonDetailView: View {
    static let logger = Logger.lessons
    var lesson: CDLesson
    var allLessons: [CDLesson] = []
    /// Where the lesson sits and who it is for (the library's).
    var standing: LibraryModel.Standing?
    /// Called after the card has saved an edit.
    var onSave: ((CDLesson) -> Void)?
    var onDone: (() -> Void)?
    /// Opens another lesson or note of the strand (‹ ›, Before this, Read first).
    var onOpen: ((CDLesson) -> Void)?
    /// Give: the library's give flow for the children it is next for.
    var onGive: ((CDLesson) -> Void)?
    /// Opens the pages on the Original album tab at this page (Show in
    /// Album, an album search result).
    var albumStart: AlbumPanelPage?

    @Environment(\.dismiss) var dismiss
    @Environment(\.managedObjectContext) var viewContext
    @Environment(\.managedObjectContext) var managedObjectContext
    @Environment(SaveCoordinator.self) var saveCoordinator
    /// The Sample Class's lessons point at the real notebook's files, so there
    /// its file actions change records only.
    @Environment(\.isSampleClassroom) var isSampleClassroom
    @Environment(\.judaicAddOn) var judaicAddOn

    var repository: LessonRepository {
        LessonRepository(context: managedObjectContext, saveCoordinator: saveCoordinator)
    }

    var existingAreas: [String] {
        Array(Set(allLessons.map { $0.area.trimmed() }.filter { !$0.isEmpty }))
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    var existingSequences: [String] {
        let area = draft.area.trimmed()
        guard !area.isEmpty else { return [] }
        return Array(Set(
            allLessons
                .filter { $0.area.trimmed().caseInsensitiveCompare(area) == .orderedSame }
                .map { $0.sequence.trimmed() }
                .filter { !$0.isEmpty }
        ))
        .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// The lesson Handoff offers to the guide's other devices: none in the
    /// Sample Class, whose lessons they don't have.
    var handoffLessonID: UUID? {
        isSampleClassroom ? nil : lesson.id
    }

    var existingSections: [String] {
        let area = draft.area.trimmed()
        let sequence = draft.sequence.trimmed()
        guard !area.isEmpty, !sequence.isEmpty else { return [] }
        return Array(Set(
            allLessons
                .filter {
                    $0.area.trimmed().caseInsensitiveCompare(area) == .orderedSame &&
                    $0.sequence.trimmed().caseInsensitiveCompare(sequence) == .orderedSame
                }
                .map { $0.section.trimmed() }
                .filter { !$0.isEmpty }
        ))
        .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    @State var isEditing = false
    /// The edit fields, tied to the lesson they were filled from.
    @State var draft = LessonEditDraft()
    /// Non-nil while the delete confirmation is up: what the delete takes with it.
    @State var pendingDeletion: LessonDeletionSummary?
    @State var showingGreatLessonTagEditor = false
    @State var showingSampleWorkEditor = false
    @State var editingSampleWork: CDSampleWork?
    /// The edit form's Add Prerequisite picker, and the lesson it picked.
    @State var showingPrerequisitePicker = false
    @State var pickedPrerequisite: CDLesson?

    @State var deleteError: String?
    /// Non-nil while Save is refused: the lesson's sub-area already has one by
    /// that name (`LessonRepository.CreationError`, Add Lesson's wording).
    @State var saveRefusal: String?
    /// The header folded to one line so the pages fill the screen
    /// (`LessonPagesFill.swift`): reading the remade pages down folds it,
    /// back to their top unfolds it, and Fill Screen toggles it by hand.
    @State var pagesFill = false

    var body: some View {
        // Copied out for the @Sendable length closure below.
        let fill = pagesFill && !isEditing
        ScrollViewReader { scroller in
        ScrollView {
            VStack(alignment: .leading, spacing: fill ? AppTheme.Spacing.compact : AppTheme.Spacing.medium) {
                if isEditing {
                    Group {
                        Text(lesson.name.isEmpty ? "Untitled Lesson" : lesson.name)
                            .font(AppTheme.ScaledFont.titleLarge)
                        editForm
                    }
                    .padding(.horizontal, AppTheme.Spacing.xlarge)
                } else {
                    Group {
                        if fill {
                            LessonPagesFoldedHeader(lesson: lesson, onGive: onGive)
                        } else {
                            LessonPageHeader(
                                lesson: lesson, standing: standing, onOpen: onOpen, onGive: onGive
                            )
                        }
                    }
                    .padding(.horizontal, AppTheme.Spacing.xlarge)
                    // Edge to edge: the pages fill the pane's width, no frame;
                    // folded, they take all of its height under the one line.
                    // @Sendable keeps the length closure off the main actor:
                    // iPadOS 27 calls it on SwiftUI's async render thread.
                    LessonPagesView(lesson: lesson, albumStart: albumStart, fillsScreen: $pagesFill)
                        .containerRelativeFrame(.vertical) { @Sendable height, _ in
                            fill ? max(420, height - 52) : max(420, height * 0.8)
                        }
                        .environment(\.pagesScroll, PagesScrollAction { scrolledDown in
                            guard scrolledDown != pagesFill else { return }
                            withAnimation(.snappy) { pagesFill = scrolledDown }
                        })
                    folds
                        .padding(.horizontal, AppTheme.Spacing.xlarge)
                }
            }
            .padding(.top, fill ? 0 : AppTheme.Spacing.large)
            .padding(.bottom, AppTheme.Spacing.large)
            .id(Self.topID)
        }
        // Folding keeps the pages in view: the one line goes to the top.
        .onChange(of: pagesFill) { _, folded in
            if folded { withAnimation(.snappy) { scroller.scrollTo(Self.topID, anchor: .top) } }
        }
        }
        .frame(minWidth: 420, minHeight: 480)
        .toolbar { lessonToolbar }
        // Handoff: the same lesson on the guide's other devices.
        .userActivity(Handoff.ActivityType.lesson, element: handoffLessonID) { id, activity in
            Handoff.describeLesson(activity, id: id, name: lesson.name)
        }
        .safeAreaInset(edge: .bottom) {
            if isEditing { editBar }
        }
        .modifier(LessonDetailAlerts(view: self))
        .sheet(isPresented: $showingGreatLessonTagEditor) {
            NavigationStack {
                GreatLessonTagEditor(lesson: lesson)
                    .navigationTitle("Tag Great Lesson")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showingGreatLessonTagEditor = false }
                        }
                    }
            }
            #if os(iOS)
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
            #else
            .frame(minWidth: 340, minHeight: 300)
            #endif
        }
        .onAppear {
            seedDrafts()
        }
    }

    private static let topID = "lessonPageTop"

    @ToolbarContentBuilder
    private var lessonToolbar: some ToolbarContent {
        if !isEditing {
            if let standing, onOpen != nil, !lesson.isTeacherNote {
                ToolbarItemGroup(placement: .primaryAction) {
                    stepButton("Previous Lesson", "chevron.left", to: standing.previous)
                        .keyboardShortcut("[", modifiers: .command)
                    stepButton("Next Lesson", "chevron.right", to: standing.next)
                        .keyboardShortcut("]", modifiers: .command)
                }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Edit", systemImage: "pencil") {
                    seedDrafts()
                    isEditing = true
                }
                .help("Edit this lesson")
                Menu("More", systemImage: "ellipsis.circle") {
                    Button(lesson.greatLesson != nil ? "Change Great Lesson…" : "Tag Great Lesson…",
                           systemImage: "globe.americas") {
                        showingGreatLessonTagEditor = true
                    }
                    #if os(macOS)
                    Button("Open in New Window", systemImage: "uiwindow.split.2x1") {
                        if let id = lesson.id { openLessonInNewWindow(id) }
                    }
                    if let link = lesson.albumLink {
                        // The album itself, in Preview (the old album reader's item).
                        Button("Open Album in Preview", systemImage: "arrow.up.forward.app") {
                            if let url = AlbumLibrary.shared.album(id: link.albumID)?.url {
                                NSWorkspace.shared.open(url)
                            } else {
                                ToastService.shared.show(
                                    "The album isn't open yet. Show Original album first, then try again.",
                                    type: .info, duration: 4
                                )
                            }
                        }
                    }
                    #endif
                    Divider()
                    Button("Delete Lesson…", systemImage: "trash", role: .destructive) { confirmDelete() }
                }
                .help("More for this lesson")
            }
        }
    }

    /// ‹ or › through the strand, in the toolbar (the path line above the
    /// name went with plan "Lessons view A + Albums fold").
    private func stepButton(_ title: String, _ systemImage: String, to target: CDLesson?) -> some View {
        Button(title, systemImage: systemImage) {
            if let target { onOpen?(target) }
        }
        .disabled(target == nil)
        .help(target.map { "\(title): \(LibraryLessonRow.name($0))" } ?? title)
    }

    /// Cancel and Save while the form is open.
    private var editBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Spacer()
                Button("Cancel") { cancelEdits() }
                Button("Save") { saveEdits() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(draft.name.trimmed().isEmpty)
            }
            .padding(.horizontal, AppTheme.Spacing.large - 4)
            .padding(.vertical, AppTheme.Spacing.compact)
            .background(.bar)
        }
    }

    func seedDrafts() {
        draft = LessonEditDraft(lesson: lesson)
    }
}

/// The page's alerts, kept off its body so it type-checks quickly.
private struct LessonDetailAlerts: ViewModifier {
    let view: LessonDetailView

    func body(content: Content) -> some View {
        content
            .alert(
                "Delete Lesson?",
                isPresented: Binding(
                    get: { view.pendingDeletion != nil },
                    set: { if !$0 { view.pendingDeletion = nil } }
                ),
                presenting: view.pendingDeletion
            ) { _ in
                Button("Delete", role: .destructive) { view.deleteLesson() }
                Button("Cancel", role: .cancel) {}
            } message: { summary in
                Text(summary.message(trashesFiles: !view.isSampleClassroom))
            }
            .alert("Couldn't Delete the Lesson", isPresented: Binding(
                get: { view.deleteError != nil },
                set: { if !$0 { view.deleteError = nil } }
            )) {
                Button("OK", role: .cancel) { view.deleteError = nil }
            } message: {
                Text(view.deleteError ?? "")
            }
            .alert(
                AppErrorMessages.Lessons.alreadyFiledTitle,
                isPresented: Binding(
                    get: { view.saveRefusal != nil },
                    set: { if !$0 { view.saveRefusal = nil } }
                ),
                presenting: view.saveRefusal
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { refusal in
                Text(refusal)
            }
    }
}

// The `#Preview` closure is expanded and type-checked in every compiler job
// for the module; a private view is checked once, in this file's job.
private struct LessonDetailViewPreview: View {
    var body: some View {
        let ctx = CoreDataStack.preview.viewContext
        let lesson = CDLesson(context: ctx)
        lesson.name = "Decimal System"
        lesson.area = "Math"
        lesson.sequence = "Number Work"
        lesson.section = "Intro to base-10"
        lesson.writeUp = "Sample write up."

        return LessonDetailView(lesson: lesson)
            .previewEnvironment()
    }
}

#Preview {
    LessonDetailViewPreview()
}
