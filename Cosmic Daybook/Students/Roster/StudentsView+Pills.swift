// StudentsView+Pills.swift
// The Students page's pills (students pills, 2026-12-12): the slim Whole
// class row, a section per level ("UPPER ELEMENTARY · 18"), each child a
// capsule with her avatar, short name, at most one tag and an orange dot
// when she is overdue, and a footer with the dot's key and the way to former
// students.

import CoreData
import SwiftUI

extension StudentsView {

    /// The page of pills. `isLarge` on iPhone and iPad mini; `isNarrow` while
    /// a child's page is open beside it.
    func pillsPage(_ snapshot: RosterSnapshot, isLarge: Bool, isNarrow: Bool) -> some View {
        // The order the pills are drawn in: former students as listed, the
        // class grouped by level.
        let ids = isShowingFormerStudents
            ? snapshot.former.compactMap(\.id)
            : Self.pillOrder(of: snapshot.shown).compactMap(\.id)
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if isShowingFormerStudents {
                    formerSection(snapshot, isLarge: isLarge)
                } else {
                    wholeClassButton
                    if uniqueStudents.isEmpty {
                        NoStudentsEmptyState { showingAddStudent = true }
                    } else if snapshot.shown.isEmpty, !searchText.trimmed().isEmpty {
                        ContentUnavailableView.search(text: searchText)
                    } else if snapshot.shown.isEmpty {
                        noChildrenShown
                    }
                    ForEach(Self.levelSections(of: snapshot.shown), id: \.level) { section in
                        pillSection(
                            title: "\(section.heading) · \(section.students.count)",
                            students: section.students, isLarge: isLarge, showsSignals: true
                        )
                    }
                }
            }
            .padding(.horizontal, isNarrow ? 16 : 24)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !isShowingFormerStudents, !uniqueStudents.isEmpty {
                footer(snapshot, isNarrow: isNarrow || isLarge)
            }
        }
        // Room for the phone's floating quick-capture button under the footer.
        .quickCaptureButtonClearance()
        .focusable()
        .focusEffectDisabled()
        .focused($pillsFocused)
        .onKeyPress(keys: [.leftArrow, .upArrow]) { _ in step(-1, in: ids) }
        .onKeyPress(keys: [.rightArrow, .downArrow]) { _ in step(1, in: ids) }
        .background {
            // Keeps ⌘N working regardless of whether the add menu is open.
            Button("") { showingAddStudent = true }
                .keyboardShortcut("n", modifiers: [.command])
                .hidden()
        }
    }

    // MARK: - Pieces

    /// No one to show and no search: the school-year lens left no one in, or
    /// every child has left.
    @ViewBuilder
    private var noChildrenShown: some View {
        if dependencies.schoolYearStore.activeRange != nil {
            ContentUnavailableView(
                "No Children in This School Year",
                systemImage: "calendar",
                description: Text("Choose another school year to see the children in it.")
            )
        } else {
            ContentUnavailableView(
                "No Children in the Class",
                systemImage: "person.3",
                description: Text("Every child has left. Former students are listed under Former students.")
            )
        }
    }

    private var wholeClassButton: some View {
        Button {
            selectedStudentID = WholeClassView.selectionID
        } label: {
            HStack {
                WholeClassRow()
                Image(systemName: "chevron.right")
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(.plain)
    }

    private func pillSection(
        title: String, students: [CDStudent], isLarge: Bool, showsSignals: Bool
    ) -> some View {
        let now = Date()
        return VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.scaled(.caption, mac: 11, weight: .semibold))
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            FlowLayout(spacing: 8) {
                ForEach(students, id: \.objectID) { student in
                    pill(student, isLarge: isLarge, showsSignals: showsSignals, now: now)
                }
            }
        }
    }

    private func pill(_ student: CDStudent, isLarge: Bool, showsSignals: Bool, now: Date) -> some View {
        let signals = viewModel.signals(for: student.id)
        let tag = showsSignals
            ? RosterSignalText.pillTag(
                signals,
                birthdays: RosterSignalText.soonBirthdays(
                    of: student, calendar: calendar, today: now, includesHebrew: addOn.hebrewBirthdays
                ),
                now: now, calendar: calendar
            )
            : RosterSignalText.formerTag(isTransferred: student.isTransferred)
        return Button { pick(student) } label: {
            StudentPill(
                student: student,
                tag: tag,
                isOverdue: showsSignals && signals.isOverdue(now: now, calendar: calendar),
                isSelected: student.id != nil && student.id == selectedStudentID,
                isLarge: isLarge
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            StudentRowMenu(
                student: student,
                onAddObservation: showsSignals ? { addObservation(for: student) } : nil,
                onGiveLesson: showsSignals ? { giveLesson(to: student) } : nil
            )
        }
    }

    private func formerSection(_ snapshot: RosterSnapshot, isLarge: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                showFormerStudents(false)
            } label: {
                Label("Back to the Class", systemImage: "chevron.left")
            }
            .buttonStyle(.borderless)
            if snapshot.former.isEmpty {
                ContentUnavailableView("No Former Students", systemImage: "person.3")
            } else {
                pillSection(
                    title: "Former students · \(snapshot.former.count)",
                    students: snapshot.former, isLarge: isLarge, showsSignals: false
                )
            }
        }
    }

    /// The dot's key, and the way to former students: on the right, or under
    /// the key in a narrow column (the open child's page beside it, a phone),
    /// where beside it the key was cut short.
    private func footer(_ snapshot: RosterSnapshot, isNarrow: Bool) -> some View {
        VStack(spacing: 0) {
            Divider()
            Group {
                if isNarrow {
                    VStack(alignment: .leading, spacing: 6) {
                        overdueKey
                        formerLink(snapshot)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        overdueKey
                        Spacer(minLength: 8)
                        formerLink(snapshot)
                    }
                }
            }
            .font(.scaled(.caption, mac: 12))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(.bar)
    }

    private var overdueKey: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            StudentPillOverdueDot()
            // At most three lines on the Mac, whatever width it is measured at:
            // unbounded, the window's minimum height came from this
            // text wrapped one word per line (about 1,470 pt), taller
            // than the screen, so the whole window slid up under the
            // title bar and lost its foot (2026-12-12).
            Text(RosterSignalText.overdueLegend)
                #if os(macOS)
                .lineLimit(3)
                #endif
                .fixedSize(horizontal: false, vertical: true)
        }
        .help("An orange dot \(RosterSignalText.overdueLegend)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Orange dot \(RosterSignalText.overdueLegend)")
    }

    @ViewBuilder
    private func formerLink(_ snapshot: RosterSnapshot) -> some View {
        if snapshot.formerCount > 0 {
            Button {
                showFormerStudents(true)
            } label: {
                Text(RosterSignalText.formerLink(snapshot.formerCount))
                    .font(.scaled(.caption, mac: 12, weight: .semibold))
                    .foregroundStyle(.tint)
            }
            .buttonStyle(.plain)
            .fixedSize()
        }
    }

    private func showFormerStudents(_ isOn: Bool) {
        isShowingFormerStudents = isOn
        selectedStudentID = nil
    }

    // MARK: - Sections

    struct LevelSection {
        let level: CDStudent.Level
        let students: [CDStudent]

        /// "Upper Elementary", "Adolescents", "Lower Elementary".
        var heading: String { level == .adolescent ? "Adolescents" : level.title }
    }

    /// The shown children grouped by level, youngest level first, each group
    /// keeping name order; empty levels left out.
    static func levelSections(of students: [CDStudent]) -> [LevelSection] {
        let byLevel = Dictionary(grouping: students, by: \.level)
        return CDStudent.Level.allCases.compactMap { level in
            guard let group = byLevel[level], !group.isEmpty else { return nil }
            return LevelSection(level: level, students: group)
        }
    }

    /// The shown children in the order their pills are drawn: by level, then
    /// name. The arrow keys and Return in the search follow this.
    static func pillOrder(of students: [CDStudent]) -> [CDStudent] {
        levelSections(of: students).flatMap(\.students)
    }
}

// MARK: - The pill

/// One child: a capsule with her avatar in her color, her short name, at most
/// one tag, and the orange dot when she is overdue. The open child's pill has
/// an accent ring.
struct StudentPill: View {
    let student: CDStudent
    let tag: RosterPillTag?
    let isOverdue: Bool
    let isSelected: Bool
    /// iPhone and iPad mini: about 54 pt tall.
    var isLarge = false

    var body: some View {
        HStack(spacing: 8) {
            StudentAvatarView(student: student, size: isLarge ? 40 : 28)
            Text(student.shortName)
                .font(isLarge ? .body.weight(.medium) : .scaled(.callout, mac: 13, weight: .medium))
                .foregroundStyle(Garden.ink)
                .lineLimit(1)
            if let tag {
                RosterTag(text: tag.text, tint: Self.tint(tag.kind))
            }
            if isOverdue {
                StudentPillOverdueDot()
            }
        }
        .padding(.leading, isLarge ? 7 : 5)
        .padding(.trailing, isLarge ? 16 : 12)
        .padding(.vertical, isLarge ? 7 : 5)
        .background(Garden.card, in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(
                    isSelected ? Garden.accent : Color.primary.opacity(0.12),
                    lineWidth: isSelected ? 2 : 0.5
                )
        }
        .contentShape(Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var spokenLabel: String {
        var parts = [student.fullName]
        if let tag { parts.append(tag.text) }
        if isOverdue { parts.append("overdue") }
        return parts.joined(separator: ", ")
    }

    static func tint(_ kind: RosterPillTag.Kind) -> Color {
        switch kind {
        case .out: return RosterStyle.absent
        case .meeting: return .blue
        case .birthday: return .orange
        case .left: return .secondary
        }
    }
}

/// The small orange dot on an overdue child's pill, and in the footer's key.
struct StudentPillOverdueDot: View {
    var body: some View {
        Circle()
            .fill(RosterStyle.overdue)
            .frame(width: 7, height: 7)
            .accessibilityHidden(true)
    }
}

/// A child's quick actions from her pill's context menu.
struct StudentRowMenu: View {
    let student: CDStudent
    var onAddObservation: (() -> Void)?
    var onGiveLesson: (() -> Void)?

    var body: some View {
        if let onAddObservation {
            Button("Add Observation", systemImage: "square.and.pencil", action: onAddObservation)
        }
        if let onGiveLesson {
            Button("Give Lesson…", systemImage: "book", action: onGiveLesson)
        }
        if onAddObservation != nil || onGiveLesson != nil {
            Divider()
        }
        #if os(macOS)
        Button("Open in New Window", systemImage: "uiwindow.split.2x1") {
            if let id = student.id { openStudentInNewWindow(id) }
        }
        #endif
        Button("Copy Name", systemImage: "doc.on.doc") {
            Pasteboard.copy(student.fullName)
        }
    }
}
