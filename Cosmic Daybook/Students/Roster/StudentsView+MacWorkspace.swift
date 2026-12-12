#if os(macOS)
import SwiftUI
import CoreData

// MARK: - Mac Workspace

extension StudentsView {

    /// The app already supplies the outer navigation split view. Using a
    /// second NavigationSplitView here makes macOS apply that outer sidebar's
    /// safe-area inset again, leaving a false blank column before the table.
    /// HSplitView provides the same user-resizable Mac workspace without
    /// nesting navigation containers.
    ///
    /// Two panes, both always present: the roster table under its level
    /// filter, with the warning legend and the way to former students below
    /// it, and the open record beside it, so the table never jumps width when
    /// a child is selected.
    func macWorkspace(_ snapshot: RosterSnapshot) -> some View {
        // Every pane fills the height, and so does the split. Neither a Table
        // nor a ContentUnavailableView asks for height on its own, so without
        // these the split takes only what its panes ask for and sits squashed
        // in the middle of the window with a blank band above it (2026-12-05).
        HSplitView {
            macRosterColumn(snapshot)
                .frame(minWidth: 640, idealWidth: 900)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            macDetailColumn
                .frame(minWidth: 380, idealWidth: 520)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(isShowingFormerStudents ? "Former Students" : "Students")
        .navigationSubtitle(
            isShowingFormerStudents
                ? "\(snapshot.former.count) former"
                : RosterSignalText.subtitle(snapshot.counts)
        )
        .searchable(text: $searchText, placement: .toolbar, prompt: "Search students")
        .onSubmit(of: .search) {
            let rows = isShowingFormerStudents ? snapshot.former : snapshot.shown
            if let first = rows.first { selectedStudentID = first.id }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) { addStudentMenu }
        }
    }

    private func macRosterColumn(_ snapshot: RosterSnapshot) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if isShowingFormerStudents {
                    Button {
                        showFormerStudents(false)
                    } label: {
                        Label("Back to the Class", systemImage: "chevron.left")
                    }
                    .controlSize(.small)
                } else {
                    RosterLevelPicker(selection: levelFilter, counts: snapshot.counts)
                        .fixedSize()
                }
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            if !isShowingFormerStudents {
                Button {
                    selectedStudentID = WholeClassView.selectionID
                } label: {
                    HStack {
                        WholeClassRow()
                        Image(systemName: "chevron.right")
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain)

                Divider()
            }

            if isShowingFormerStudents {
                FormerStudentsTableView(students: snapshot.former, selectedStudentID: $selectedStudentID)
            } else {
                StudentsTableView(
                    students: snapshot.shown,
                    signals: { viewModel.signals(for: $0) },
                    selectedStudentID: $selectedStudentID,
                    onAddObservation: addObservation(for:),
                    onGiveLesson: giveLesson(to:)
                )

                Divider()

                RosterFooter(
                    formerCount: snapshot.formerCount,
                    hint: "Click a child to open.",
                    onShowFormer: { showFormerStudents(true) }
                )
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
        .background {
            Button("") { showingAddStudent = true }
                .keyboardShortcut("n", modifiers: [.command])
                .hidden()
        }
    }

    private func showFormerStudents(_ isOn: Bool) {
        isShowingFormerStudents = isOn
        selectedStudentID = nil
    }

    @ViewBuilder
    private var macDetailColumn: some View {
        if let student = selectedStudent {
            studentRecord(student)
        } else {
            noChildOpen
        }
    }
}
#endif
