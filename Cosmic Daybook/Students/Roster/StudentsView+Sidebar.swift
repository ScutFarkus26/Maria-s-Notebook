import SwiftUI
import CoreData

// MARK: - Sidebar (Roster List, iPhone and iPad)

extension StudentsView {

    func sidebarColumn(_ snapshot: RosterSnapshot) -> some View {
        rosterList(snapshot)
            .navigationTitle("Students")
            .navigationSubtitle(RosterSignalText.subtitle(snapshot.counts))
            .inlineNavigationTitle()
            .navigationSplitViewColumnWidth(min: 320, ideal: 380)
            .searchable(text: $searchText, placement: .sidebar, prompt: "Search students")
            .onSubmit(of: .search) {
                if let first = snapshot.shown.first {
                    selectedStudentID = first.id
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if !uniqueStudents.isEmpty {
                    levelHeader(snapshot)
                }
            }
            .toolbar { sidebarToolbar }
            .background {
                // Keeps ⌘N working regardless of whether the add menu is open.
                Button("") { showingAddStudent = true }
                    .keyboardShortcut("n", modifiers: [.command])
                    .hidden()
            }
    }

    private func levelHeader(_ snapshot: RosterSnapshot) -> some View {
        RosterLevelPicker(selection: levelFilter, counts: snapshot.counts)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.bar)
            .overlay(alignment: .bottom) { Divider() }
    }

    @ViewBuilder
    private func rosterList(_ snapshot: RosterSnapshot) -> some View {
        if uniqueStudents.isEmpty {
            NoStudentsEmptyState { showingAddStudent = true }
        } else if snapshot.shown.isEmpty && snapshot.former.isEmpty {
            emptyFilterState
        } else {
            List(selection: $selectedStudentID) {
                Section {
                    WholeClassRow()
                        .tag(WholeClassView.selectionID)
                }
                ForEach(levelSections(of: snapshot.shown), id: \.level) { section in
                    Section {
                        ForEach(section.students, id: \.objectID) { student in
                            listRow(for: student)
                        }
                        .onMove(perform: manualMoveHandler(for: section.students))
                    } header: {
                        Text("\(section.title) · \(section.students.count)")
                    }
                }
                footerSection(snapshot)
            }
            .quickCaptureButtonClearance()
        }
    }

    private struct LevelSection {
        let level: CDStudent.Level
        let students: [CDStudent]

        var title: String { level.title }
    }

    /// The shown children grouped by level, youngest level first, each group
    /// keeping the active sort.
    private func levelSections(of students: [CDStudent]) -> [LevelSection] {
        let byLevel = Dictionary(grouping: students, by: \.level)
        return CDStudent.Level.allCases.compactMap { level in
            guard let group = byLevel[level], !group.isEmpty else { return nil }
            return LevelSection(level: level, students: group)
        }
    }

    /// Reordering is only available in manual sort; nil disables the move affordance.
    private func manualMoveHandler(for subset: [CDStudent]) -> ((IndexSet, Int) -> Void)? {
        guard sortOrder == .manual else { return nil }
        return { source, destination in
            handleManualReorder(from: source, to: destination, in: subset)
        }
    }

    @ViewBuilder
    private var emptyFilterState: some View {
        if !searchText.isEmpty {
            ContentUnavailableView.search(text: searchText)
        } else {
            ContentUnavailableView {
                Label("No Students Match", systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text("No one in the class is at this level.")
            } actions: {
                Button("Show All Students") {
                    studentsFilterRaw = StudentsFilter.all.storageValue
                }
            }
        }
    }

    // The tag must be a non-optional UUID: List(selection: Binding<UUID?>) only
    // matches tags of exactly UUID, so tagging with the optional `student.id`
    // makes every row silently unselectable.
    @ViewBuilder
    private func listRow(for student: CDStudent, former: Bool = false) -> some View {
        let row = StudentListRow(
            student: student,
            sortOrder: former ? .alphabetical : sortOrder,
            signals: former ? nil : viewModel.signals(for: student.id),
            onAddObservation: former ? nil : { addObservation(for: student) },
            onGiveLesson: former ? nil : { giveLesson(to: student) }
        )
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !former {
                Button {
                    giveLesson(to: student)
                } label: {
                    Label("Lesson", systemImage: "book")
                }
                .tint(.orange)
                Button {
                    addObservation(for: student)
                } label: {
                    Label("Observe", systemImage: "square.and.pencil")
                }
                .tint(.blue)
            }
        }
        if let id = student.id {
            row.tag(id)
        } else {
            row.selectionDisabled()
        }
    }

    /// The last section: what the warning means and the one way to former
    /// students; once opened, their rows in its place.
    @ViewBuilder
    private func footerSection(_ snapshot: RosterSnapshot) -> some View {
        if isShowingFormerStudents {
            Section {
                ForEach(snapshot.former, id: \.objectID) { student in
                    listRow(for: student, former: true)
                }
            } header: {
                HStack {
                    Text(RosterSignalText.formerLink(snapshot.former.count))
                    Spacer()
                    Button("Hide") {
                        withAnimation { isShowingFormerStudents = false }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
                }
            }
        } else {
            Section {
            } footer: {
                RosterFooter(
                    formerCount: snapshot.formerCount,
                    onShowFormer: { withAnimation { isShowingFormerStudents = true } }
                )
                .padding(.top, 4)
            }
        }
    }
}
