// UpNextRunningListView.swift
// The Up next page (plan "Up next running list", step 4): the lessons to
// give, in order, with the times they will probably happen. List | Calendar
// | Children. The guide drags to reorder and pins what must stay put; times
// move by themselves around lunch, recess, quiet time, specials and the
// children's groups. Notes for Claude sit at the bottom, in full.

import CoreData
import SwiftUI

struct UpNextRunningListView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator
    @Environment(\.isSampleClassroom) private var isSampleClassroom
    @Environment(\.appRouter) private var appRouter
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #endif

    enum Mode: String, CaseIterable, Identifiable {
        case list = "List", board = "Board", calendar = "Calendar", children = "Children"
        var id: String { rawValue }
    }

    @State private var model = UpNextTodayModel()
    @State private var list = UpNextRunningList.empty
    @State private var mode: Mode = .list
    @State private var didSetUp = false
    @State private var printProblem: String?
    /// A pin that would give a child two lessons in one half day, waiting
    /// for Danny's yes (`UpNextHalfDayCheck`).
    @State private var pinQuestion: (token: UpNextToken, text: String)?
    /// The lesson a row's click or tap opened.
    @State private var opened: UpNextOpenedLesson?
    /// The child whose lessons are the only ones shown (upper-cased id), or
    /// nil for everyone (`UpNextStudentFilter`).
    @State private var studentFilter: String?
    /// The Calendar's Away lane (`UpNextRunningCalendar.showsAwayKey`).
    @AppStorage(UpNextRunningCalendar.showsAwayKey) private var showsAway = true

    /// The list as shown: only the filtered child's lessons, when one is picked.
    private var shown: UpNextRunningList { UpNextStudentFilter.list(list, only: studentFilter) }

    private var filterName: String? {
        studentFilter.map { list.names[$0] ?? "A child" }
    }

    private var calendar: Calendar { AppCalendar.shared }

    var body: some View {
        content
            .navigationTitle("Up next")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Show", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
                if mode == .calendar { ToolbarItem(placement: .primaryAction) { awayToggle } }
                ToolbarItem(placement: .primaryAction) { studentFilterMenu }
                ToolbarItem(placement: .primaryAction) {
                    Button("Print Day Sheet", systemImage: "printer") { printDaySheet() }
                        .help("Prints today's lessons with their times, in two halves")
                        .disabled(list.rows.isEmpty)
                }
            }
            .onAppear(perform: setUp)
            .onReceiveWhenVisible(TodayViewModel.inputChanges(), catchUpOnAppear: true) { reload() }
            .task {
                // The times move with the clock: once a minute is plenty.
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                    reload()
                }
            }
            .alert("Two lessons in one half day", isPresented: showsPinQuestion) {
                Button("Give Both") {
                    if let token = pinQuestion?.token { ledger.setPinned(true, token) }
                    save("Pin a lesson")
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(pinQuestion?.text ?? "")
            }
            .alert("Couldn't print", isPresented: showsPrintProblem) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(printProblem ?? "")
            }
            .sheet(item: $opened) { lesson in
                UpNextLessonSheet(
                    opened: lesson, model: model, names: list.names,
                    onChange: rebuild, onClose: { opened = nil }
                )
            }
    }

    @ViewBuilder
    private var content: some View {
        if list.rows.isEmpty {
            ContentUnavailableView {
                Label("Nothing up next", systemImage: "list.number")
            } description: {
                Text(emptyReason)
            }
        } else if shown.rows.isEmpty, let filterName {
            ContentUnavailableView {
                Label("Nothing up next for \(filterName)", systemImage: "person.crop.circle.badge.questionmark")
            } description: {
                Text("Up next has no lessons lined up for \(filterName) right now.")
            } actions: {
                Button("Show Everyone") { studentFilter = nil }
            }
        } else {
            switch mode {
            case .list: listView
            case .board: UpNextStrandBoard(list: shown, only: studentFilter, model: model, onOpen: open)
            case .calendar:
                UpNextRunningCalendar(list: shown, today: Date(), onOpen: open, ledger: model.ledger, onChange: rebuild)
            case .children: UpNextRunningChildren(list: shown, today: Date(), onOpen: open)
            }
        }
    }

    // MARK: - Filter by student

    /// The toolbar's Student menu: Everyone, or one child's lessons only.
    private var studentFilterMenu: some View {
        Menu {
            Picker("Student", selection: $studentFilter) {
                Text("Everyone").tag(String?.none)
                Divider()
                ForEach(UpNextStudentFilter.children(in: list), id: \.id) { child in
                    Text(child.name).tag(String?.some(child.id))
                }
            }
            .pickerStyle(.inline)
        } label: {
            Label(
                filterName ?? "Everyone",
                systemImage: studentFilter == nil
                    ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill"
            )
            .labelStyle(.titleAndIcon)
        }
        .help("Show one student's lessons only")
        .accessibilityLabel(filterName.map { "Student filter: \($0)" } ?? "Student filter: Everyone")
        .disabled(list.rows.isEmpty && studentFilter == nil)
    }

    /// Why the list is empty: waiting on the Mac, else the subjects with no
    /// strand picked (children with none are skipped there, so a class with
    /// no picks, such as a new Sample Class, plans nothing), else the rule.
    private var emptyReason: String {
        if let waiting = model.waitingOnMac { return waiting }
        let rule = "Up next fills this list on school days from the lessons each child needs."
        guard !model.noStrandLines.isEmpty else { return rule }
        let how = "Pick strands in Today's Week Grid (the + menu): tap a child's cell in that subject."
        return ([rule] + model.noStrandLines + [how]).joined(separator: "\n\n")
    }

    // MARK: - List

    private var listView: some View {
        List {
            Section {
                ForEach(Array(shown.rows.enumerated()), id: \.element.id) { index, row in
                    // One view per row, so drag offsets stay the rows' own.
                    VStack(alignment: .leading, spacing: 6) {
                        if index == shown.firstDayEndsBefore { endsHereLine }
                        UpNextRunningRowView(
                            row: row, dayName: dayName, names: list.names,
                            onPin: { setPinned(!row.isPinned, row) },
                            onLength: { setLength($0, row) },
                            onOpen: { open(row) },
                            onSpecialCase: openSpecialCase
                        )
                        if index == shown.rows.count - 1, shown.firstDayEndsBefore == shown.rows.count { endsHereLine }
                    }
                    .moveDisabled(row.isGiven || row.isStarted)
                }
                .onMove(perform: move)
            } header: {
                if let filterName {
                    HStack {
                        Text("Only \(filterName)'s lessons")
                        Spacer()
                        Button("Show Everyone") { studentFilter = nil }
                            .buttonStyle(.borderless)
                    }
                }
            } footer: {
                Text("Drag to change the order. Times are estimates and move by themselves.")
            }
            Section("Notes for Claude") {
                UpNextNotesView(canDelete: false)
            }
        }
        #if os(macOS)
        .listStyle(.inset)
        #endif
    }

    private var endsHereLine: some View {
        HStack(spacing: 8) {
            Rectangle().frame(height: 1)
            Text("Today probably ends here").font(AppTheme.ScaledFont.caption).fixedSize()
            Rectangle().frame(height: 1)
        }
        .foregroundStyle(.orange)
        .accessibilityElement(children: .combine)
    }

    private func dayName(_ index: Int) -> String {
        guard list.days.indices.contains(index) else { return "Later" }
        return UpNextRunningWords.dayName(list.days[index].day, today: Date(), calendar: calendar)
    }

    /// A row's click or tap: the lesson's page, with Start and Given.
    private func open(_ row: UpNextRunningRow) {
        opened = UpNextOpenedLesson(row: row, dayName: dayName)
    }

    // MARK: - Loading

    private func setUp() {
        guard !didSetUp else { return }
        didSetUp = true
        // On a weekend or holiday the list shows the next school day onward.
        model.looksAheadOnDaysOff = true
        if isSampleClassroom { model.useSampleClass() }
        reload()
    }

    private func reload() {
        model.refreshIfNeeded(context: viewContext, day: Date())
        rebuild()
    }

    private func rebuild() {
        list = UpNextRunningListBuilder.build(from: model, context: viewContext)
    }

    // MARK: - Changes

    private var ledger: UpNextLedger { model.ledger.withRecords(in: viewContext) }

    private func move(from source: IndexSet, to destination: Int) {
        // A drag on one child's lessons moves the same lessons on the whole list.
        guard let whole = UpNextStudentFilter.wholeListMove(
            from: source, to: destination, shown: UpNextStudentFilter.indexes(of: studentFilter, in: list)
        ) else { return }
        let tokens = UpNextListOrder.move(
            list.rows.map(\.token), from: whole.source, to: whole.destination, pins: ledger.pins
        )
        ledger.setListOrder(tokens)
        save("Reorder Up next")
    }

    private func setPinned(_ isOn: Bool, _ row: UpNextRunningRow) {
        ledger.setPinned(isOn, row.token)
        if isOn, UpNextSettingsStore.current.warnTwoInHalf {
            // Asked first when the pin keeps a child's second lesson in a half
            // (unless How it plans, step 5, says not to ask).
            let pinned = UpNextRunningListBuilder.build(from: model, context: viewContext)
            if let text = UpNextHalfDayCheck.question(for: row.token, in: pinned) {
                ledger.setPinned(false, row.token)
                pinQuestion = (row.token, text)
                return
            }
        }
        save(isOn ? "Pin a lesson" : "Unpin a lesson")
    }

    private var showsPinQuestion: Binding<Bool> {
        Binding(get: { pinQuestion != nil }, set: { if !$0 { pinQuestion = nil } })
    }

    private func setLength(_ minutes: Int?, _ row: UpNextRunningRow) {
        ledger.setLength(minutes, lessonID: row.lessonID)
        save("Set a lesson's length")
    }

    private func save(_ reason: String) {
        saveCoordinator.save(viewContext, reason: reason)
        rebuild()
    }

    // MARK: - Print

    private var showsPrintProblem: Binding<Bool> {
        Binding(get: { printProblem != nil }, set: { if !$0 { printProblem = nil } })
    }

    /// A Why line that names a special case opens it in Settings › Up next.
    private func openSpecialCase(_ id: String) {
        #if os(macOS)
        UpNextSpecialCaseLink.open(id, router: appRouter) { openSettings() }
        #else
        UpNextSpecialCaseLink.open(id, router: appRouter) {}
        #endif
    }

    private func printDaySheet() {
        guard let document = UpNextDaySheet.document(list: list, today: Date()),
              PDFPrinting.present(document, jobName: "Day sheet") else {
            printProblem = "Couldn't open the print window. Try again."
            return
        }
    }
}

extension UpNextRunningListView {
    /// The Calendar's Away: the lane of children with another teacher or at an event.
    private var awayToggle: some View {
        Toggle(isOn: $showsAway) { Label("Away", systemImage: "person.2") }
            .toggleStyle(.button)
            .help("Show the children away with another teacher or at an event")
    }
}

/// One lesson: its time, name, children and why it moved.
struct UpNextRunningRowView: View {
    let row: UpNextRunningRow
    let dayName: (Int) -> String
    let names: [String: String]
    var onPin: (() -> Void)?
    var onLength: ((Int?) -> Void)?
    /// A click or tap anywhere but the pin opens the lesson.
    var onOpen: (() -> Void)?
    /// A Why line that names a special case opens it (by its id); without
    /// this the line is plain words.
    var onSpecialCase: ((String) -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .trailing, spacing: 2) {
                Text(timeText)
                    .font(AppTheme.ScaledFont.bodySemibold)
                    .monospacedDigit()
                    .foregroundStyle(row.timed.isEstimate ? .secondary : .primary)
                if let day = row.timed.dayIndex, day > 0 {
                    Text(dayName(day)).font(AppTheme.ScaledFont.captionSmall).foregroundStyle(.secondary)
                }
            }
            .frame(minWidth: 64, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(row.lessonName).font(AppTheme.ScaledFont.body)
                    if row.isGiven {
                        Label("Given", systemImage: "checkmark.circle.fill")
                            .labelStyle(.iconOnly).foregroundStyle(.green)
                    } else if row.isStarted {
                        Text("Started").font(AppTheme.ScaledFont.captionSmall).foregroundStyle(.orange)
                    }
                }
                Text(row.childNames).font(AppTheme.ScaledFont.caption).foregroundStyle(.secondary)
                if !row.isGiven {
                    ForEach(row.readyChecks, id: \.self) { check in
                        Label(check, systemImage: "exclamationmark.circle")
                            .font(AppTheme.ScaledFont.captionSmall).foregroundStyle(.orange)
                    }
                }
                if !row.isGiven, let why = row.why {
                    if let id = row.specialCaseID, let onSpecialCase {
                        Button { onSpecialCase(id) } label: {
                            HStack(spacing: 3) {
                                Text("Why: " + why)
                                Image(systemName: "chevron.forward").imageScale(.small)
                            }
                            .font(AppTheme.ScaledFont.captionSmall)
                            .upNextHitTarget()
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.tint)
                        .help("Open this special case in Settings")
                        .accessibilityHint("Opens the special case in Settings")
                    } else {
                        Text("Why: " + why).font(AppTheme.ScaledFont.captionSmall).foregroundStyle(.secondary)
                    }
                }
                if let note = UpNextRunningWords.note(for: row.timed, names: names, dayName: dayName) {
                    Text(note).font(AppTheme.ScaledFont.captionSmall).foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 8)
            if let onPin, !row.isGiven {
                Button(action: onPin) {
                    Image(systemName: row.isPinned ? "pin.fill" : "pin")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(row.isPinned ? Color.accentColor : Color.secondary)
                .help(row.isPinned ? "Unpin: let it move with the list" : "Pin: keep it in this place")
                .accessibilityLabel(row.isPinned ? "Unpin" : "Pin")
            }
        }
        .padding(.vertical, 2)
        .upNextOpensOnTap(onOpen)
        .contextMenu {
            if let onOpen {
                Button("Open Lesson", systemImage: "doc.text.magnifyingglass", action: onOpen)
            }
            if let onLength {
                Menu("Length: \(row.length) min") {
                    ForEach([15, 20, 30, 45, 60], id: \.self) { minutes in
                        Button("\(minutes) minutes") { onLength(minutes) }
                    }
                    Divider()
                    Button("Usual length") { onLength(nil) }
                }
            }
        }
    }

    private var timeText: String {
        row.timed.dayIndex == nil ? "—" : UpNextRunningWords.time(of: row.timed)
    }
}

/// A click or tap on an Up next lesson opens it: the whole row or box, as a
/// button for VoiceOver. A button inside (the pin) keeps its own tap, and a
/// drag still reorders. Nothing when there's nothing to open (pictures, print).
private struct UpNextOpensOnTap: ViewModifier {
    let action: (() -> Void)?

    func body(content: Content) -> some View {
        if let action {
            content
                .contentShape(Rectangle())
                .onTapGesture(perform: action)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(named: "Open Lesson", action)
        } else {
            content
        }
    }
}

extension View {
    func upNextOpensOnTap(_ action: (() -> Void)?) -> some View {
        modifier(UpNextOpensOnTap(action: action))
    }
}
