// ReadyForTomorrowSections.swift
// "Ready for <day>" as sections of a list (plan "Ready for tomorrow"): in
// Today's 3 PM wrap-up, and in the Wrap Up sheet on a day off. A wide window
// shows the three parts one after another; a narrow one (iPad mini, iPhone)
// shows one at a time, picked at the top.
//
// Everything is read-only but Move (the plan to another day) and Open
// lesson. A shelf row tapped fades for this viewing only.

import Combine
import CoreData
import SwiftUI

struct ReadyForTomorrowSections: View {
    let ready: ReadyForTomorrow?
    /// Moves when the caller should read again (Today's reload).
    var reloadToken = 0
    /// Reads (again): on appearing and when `reloadToken` moves.
    let onLoad: () -> Void
    /// Reads again after a lesson or plan was saved elsewhere; `onLoad`
    /// when nil.
    var onSaved: (() -> Void)?
    /// After Move: the caller reads again.
    let onChange: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dependencies) private var dependencies
    @Environment(\.openURL) private var openURL
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var part: Part = .runThrough
    @State private var checkedOff: Set<String> = []
    /// The Look over row whose Move… is open.
    @State private var moving: String?
    @State private var message: String?
    /// The `reloadToken` last read for; nil before the first read.
    @State private var loadedFor: Int?
    /// Set by any save of a lesson (its materials, nickname, write-up) or a
    /// plan (the next day's lessons), here or elsewhere; cleared by each read.
    @State private var changes: ManagedObjectChangeFlag?
    /// Counts those saves, so a read waits for a burst to settle.
    @State private var saves = 0

    enum Part: String, CaseIterable, Identifiable {
        case runThrough = "Run through"
        case day = "The day"
        case children = "Children"
        var id: String { rawValue }
    }

    /// iPhone, a narrow window, and the iPad mini, whose tabs hand each page
    /// the iPad's regular size class (`RootAdaptiveTabs.usesBottomTabBar`).
    private var isNarrow: Bool {
        #if os(iOS)
        sizeClass == .compact || RootAdaptiveTabs.usesBottomTabBar
        #else
        sizeClass == .compact
        #endif
    }

    var body: some View {
        Group {
            headerSection
            if let ready {
                if isNarrow {
                    pickerSection
                    switch part {
                    case .runThrough: runThrough(ready)
                    case .day: theDay(ready)
                    case .children: children(ready)
                    }
                } else {
                    runThrough(ready)
                    theDay(ready)
                    children(ready)
                }
            }
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        Section {
            if let ready {
                Text(ready.subtitle)
                    .font(AppTheme.ScaledFont.callout)
                    .foregroundStyle(.secondary)
                if ready.lessons.isEmpty {
                    Text("Nothing is planned yet.")
                        .font(AppTheme.ScaledFont.callout)
                        .foregroundStyle(.secondary)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, alignment: .leading)
            }
            if let message {
                Text(message).font(AppTheme.ScaledFont.caption).foregroundStyle(.secondary)
            }
        } header: {
            // The header always draws, so it carries the loading: a modifier
            // on a Section or the Group is copied onto every row, and each
            // copy would read again. Rows come and go as the list scrolls, so
            // a read happens only for a token not read yet.
            HStack(alignment: .firstTextBaseline) {
                ReadyHeading(title: ready?.title ?? "Next school day")
                Spacer(minLength: 8)
                if let ready { printMenu(ready) }
            }
            .onAppear(perform: loadIfNeeded)
            .onChange(of: reloadToken) { loadIfNeeded() }
            .onReceive(Self.inputSaves()) { saves &+= 1 }
            // A save seen here (or missed while scrolled away) reads again,
            // unless a read since has already taken it in: this page's own
            // answers and moves read at once, and their saves ask no more.
            .task(id: saves) {
                do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
                guard ready != nil, let changes, changes.consume(pendingIn: viewContext) else { return }
                (onSaved ?? onLoad)()
            }
        }
    }

    private var pickerSection: some View {
        Section {
            Picker("Show", selection: $part) {
                ForEach(Part.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(minHeight: 44)
            .listRowBackground(Color.clear)
        }
    }

    private func printMenu(_ ready: ReadyForTomorrow) -> some View {
        Menu {
            ForEach(ReadyPrint.Kind.allCases) { kind in
                Button(kind.title) {
                    Task {
                        let text = await ReadyPrint.print(kind, ready: ready, context: viewContext)
                        ToastService.shared.showInfo(text, duration: 4)
                    }
                }
            }
        } label: {
            Label("Print…", systemImage: "printer")
        }
        .menuStyle(.button)
        .buttonStyle(.bordered)
        .controlSize(.small)
        .fixedSize()
        .textCase(nil)
        .accessibilityLabel("Print for \(ready.dayName)")
    }

    // MARK: - Run through

    @ViewBuilder
    private func runThrough(_ ready: ReadyForTomorrow) -> some View {
        Section {
            if ready.lookOver.isEmpty {
                quiet("Nothing to look over.")
            }
            ForEach(ready.lookOver) { item in lookOverRow(item) }
        } header: {
            ReadyHeading(title: "Look over")
        }
        Section {
            if ready.shelf.isEmpty {
                quiet(ready.lessons.isEmpty ? "No lessons, so nothing to set out."
                      : "No materials are listed for these lessons. Add them on each lesson's page.")
            }
            ForEach(ready.shelf) { group in
                VStack(alignment: .leading, spacing: 6) {
                    Text(group.lessonName).font(AppTheme.ScaledFont.calloutSemibold)
                    ForEach(group.items, id: \.self) { item in shelfRow(item, group: group.id) }
                }
                .padding(.vertical, 2)
            }
        } header: {
            ReadyHeading(title: "Check the shelf")
        }
    }

    private func lookOverRow(_ item: ReadyForTomorrow.LookOver) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol(item.kind))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(item.text)
                .font(AppTheme.ScaledFont.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            switch item.kind {
            case .noPages(let lessonID):
                Button("Open Lesson") { openLesson(lessonID) }
                    .buttonStyle(.bordered).controlSize(.small)
                    .frame(minHeight: 44)
            case .clash(let plan?):
                // The day picker hangs on this button, so the Mac's popover
                // points at it; keyed by the row, as two lines can name one plan.
                Button("Move…") { moving = item.id }
                    .buttonStyle(.bordered).controlSize(.small)
                    .frame(minHeight: 44)
                    .accessibilityLabel("Move this lesson to another day")
                    .modifier(DayPickerPresentation(
                        isPresented: Binding(
                            get: { moving == item.id },
                            set: { if !$0, moving == item.id { moving = nil } }
                        ),
                        initialDay: ready?.day,
                        // The plan from the row: the picker clears `moving`
                        // before it hands back the day.
                        onPick: { day in move(plan, to: day) }
                    ))
            case .clash(nil), .notReady, .reminder:
                EmptyView()
            }
        }
    }

    private func symbol(_ kind: ReadyLookOverKind) -> String {
        switch kind {
        case .noPages: "doc.badge.plus"
        case .clash: "exclamationmark.triangle"
        case .notReady: "person.crop.circle.badge.questionmark"
        case .reminder: "bell"
        }
    }

    private func shelfRow(_ item: String, group: String) -> some View {
        let key = "\(group)|\(item)"
        let isChecked = checkedOff.contains(key)
        return Button {
            if isChecked { checkedOff.remove(key) } else { checkedOff.insert(key) }
        } label: {
            Label(item, systemImage: isChecked ? "checkmark.circle.fill" : "circle")
                .font(AppTheme.ScaledFont.callout)
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isChecked ? 0.4 : 1)
        .accessibilityValue(isChecked ? "Checked" : "")
        .accessibilityHint("Fades it while you look; nothing is saved")
    }

    // MARK: - The day

    @ViewBuilder
    private func theDay(_ ready: ReadyForTomorrow) -> some View {
        Section {
            ForEach(Array(ready.goodToKnow.enumerated()), id: \.offset) { _, line in
                Text(line).font(AppTheme.ScaledFont.callout)
            }
            half("Morning", ready.morning)
            half("Afternoon", ready.afternoon)
            if !ready.untimed.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("No set time").font(AppTheme.ScaledFont.caption).foregroundStyle(.secondary)
                    ForEach(ready.untimed) { lesson in
                        line(time: "", title: lesson.name, detail: lesson.childNames, isBlock: false)
                    }
                }
            }
        } header: {
            ReadyHeading(title: "The day")
        }
    }

    private func half(_ title: String, _ lines: [ReadyForTomorrow.DayLine]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(AppTheme.ScaledFont.caption).foregroundStyle(.secondary)
            if lines.isEmpty {
                Text("Nothing planned").font(AppTheme.ScaledFont.callout).foregroundStyle(.tertiary)
            }
            ForEach(lines) { item in
                line(time: item.time, title: item.title, detail: item.detail, isBlock: item.isBlock)
            }
        }
        .padding(.vertical, 2)
    }

    private func line(time: String, title: String, detail: String, isBlock: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(time)
                .monospacedDigit()
                .frame(minWidth: 52, alignment: .leading)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(isBlock ? AppTheme.ScaledFont.callout : AppTheme.ScaledFont.calloutSemibold)
                if !detail.isEmpty {
                    Text(detail).font(AppTheme.ScaledFont.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
        .foregroundStyle(isBlock ? .secondary : .primary)
        .accessibilityElement(children: .combine)
    }
}

extension ReadyForTomorrowSections {

    // MARK: - Loading

    /// What "Ready for <day>" reads that Today's own reload doesn't follow.
    nonisolated static let inputEntities: Set<String> = ["Lesson", "LessonAssignment"]

    /// Saves touching `inputEntities`, on any context, on the main run loop.
    nonisolated static func inputSaves() -> some Publisher<Void, Never> {
        let entities = inputEntities
        return NotificationCenter.default.publisher(for: .NSManagedObjectContextDidSave)
            .filter { @Sendable note in ManagedObjectChangeScope.saveTouches(entities, in: note.userInfo) }
            .map { @Sendable _ in () }
            .receive(on: RunLoop.main)
    }

    private func loadIfNeeded() {
        guard loadedFor != reloadToken || ready == nil else { return }
        loadedFor = reloadToken
        load()
    }

    /// Reads now, taking in every change saved so far.
    private func load() {
        if let changes {
            _ = changes.consume(pendingIn: viewContext)
        } else {
            changes = ManagedObjectChangeFlag(
                entityNames: Self.inputEntities, context: viewContext, listensForImportSignal: false
            )
            _ = changes?.consume(pendingIn: viewContext)
        }
        onLoad()
    }

    // MARK: - Children

    @ViewBuilder
    private func children(_ ready: ReadyForTomorrow) -> some View {
        Section {
            let rows = ready.gettingReady
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(row.childName) · \(row.work)").font(AppTheme.ScaledFont.callout)
                    Text("Before \(row.lessonName), \(row.time)")
                        .font(AppTheme.ScaledFont.caption).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            if rows.isEmpty {
                quiet(ready.lessons.isEmpty ? "No lessons planned yet." : "Everyone is ready.")
            } else if ready.someoneHasNothingOpen {
                quiet("Everyone else is ready.")
            }
        } header: {
            ReadyHeading(title: "Children getting ready")
        }
    }

    // MARK: - Actions

    private func quiet(_ text: String) -> some View {
        Text(text).font(AppTheme.ScaledFont.callout).foregroundStyle(.secondary)
    }

    private func openLesson(_ id: UUID) {
        guard let url = URL(string: "cosmicdaybook://lesson/\(id.uuidString)") else { return }
        openURL(url)
    }

    private func move(_ objectID: NSManagedObjectID, to day: Date) {
        moving = nil
        guard let plan = viewContext.existing(CDLessonAssignment.self, objectID), !plan.isDeleted,
              !plan.isGiven else {
            message = "That lesson has changed. Look again."
            onChange()
            return
        }
        let transaction = ContextMutationTransaction(context: viewContext)
        // A move expresses a day: a set time stays, as Today's Bump keeps it.
        plan.schedule(onDay: day, keepingTimeUsing: AppCalendar.shared)
        // Earlier work's check-ins follow the lesson (the lesson loop).
        PracticeCheckInTiming.followPlannedLessons([plan], in: viewContext)
        guard dependencies.saveCoordinator.save(viewContext, reason: "Ready for tomorrow: move", alertOnFailure: false)
        else {
            transaction.rollback()
            message = "Couldn't move the lesson. Try again."
            return
        }
        transaction.commit()
        // The caller reads again now; the save itself needs no second read.
        _ = changes?.consume(pendingIn: viewContext)
        PresentationDetailUtilities.notifyInboxRefresh()
        message = "Moved to \(day.formatted(ReadyForTomorrow.dateStyle().weekday(.wide).month(.abbreviated).day()))."
        onChange()
    }
}
