// ReadyForTomorrowSections.swift
// "Ready for <day>" as sections of a list (plan "Ready for tomorrow"): in
// Today's 3 PM wrap-up, and in the Wrap Up sheet on a day off. A wide window
// shows the three parts one after another; a narrow one (iPad mini, iPhone)
// shows one at a time, picked at the top.
//
// Everything is read-only but Move (the plan to another day) and Open
// lesson. A shelf row tapped fades for this viewing only.

import CoreData
import SwiftUI

struct ReadyForTomorrowSections: View {
    let ready: ReadyForTomorrow?
    /// Moves when the caller should read again (Today's reload).
    var reloadToken = 0
    /// Reads (again): on appearing and when `reloadToken` moves.
    let onLoad: () -> Void
    /// After Move: the caller reads again.
    let onChange: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dependencies) private var dependencies
    @Environment(\.openURL) private var openURL
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var part: Part = .runThrough
    @State private var checkedOff: Set<String> = []
    @State private var moving: NSManagedObjectID?
    @State private var message: String?

    enum Part: String, CaseIterable, Identifiable {
        case runThrough = "Run through"
        case day = "The day"
        case children = "Children"
        var id: String { rawValue }
    }

    private var isNarrow: Bool { sizeClass == .compact }

    var body: some View {
        Group {
            // The header always draws, so it carries the loading and the day
            // picker: on the Group they would be copied onto every section.
            headerSection
                .onAppear(perform: onLoad)
                .onChange(of: reloadToken) { onLoad() }
                .modifier(DayPickerPresentation(
                    isPresented: Binding(get: { moving != nil }, set: { if !$0 { moving = nil } }),
                    initialDay: ready?.day,
                    onPick: move
                ))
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
            HStack(alignment: .firstTextBaseline) {
                ReadyHeading(title: ready?.title ?? "Next school day")
                Spacer(minLength: 8)
                if let ready { printMenu(ready) }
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
                    ForEach(group.items, id: \.self) { item in shelfRow(item, lesson: group.lessonName) }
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
                Button("Move…") { moving = plan }
                    .buttonStyle(.bordered).controlSize(.small)
                    .frame(minHeight: 44)
                    .accessibilityLabel("Move this lesson to another day")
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

    private func shelfRow(_ item: String, lesson: String) -> some View {
        let key = "\(lesson)|\(item)"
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
            ForEach(ready.goodToKnow, id: \.self) { line in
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

    private func move(to day: Date) {
        guard let objectID = moving else { return }
        moving = nil
        guard let plan = viewContext.existing(CDLessonAssignment.self, objectID), !plan.isDeleted,
              !plan.isGiven else {
            message = "That lesson has changed. Look again."
            onChange()
            return
        }
        let transaction = ContextMutationTransaction(context: viewContext)
        plan.schedule(onDay: day, using: AppCalendar.shared)
        guard dependencies.saveCoordinator.save(viewContext, reason: "Ready for tomorrow: move", alertOnFailure: false)
        else {
            transaction.rollback()
            message = "Couldn't move the lesson. Try again."
            return
        }
        transaction.commit()
        PresentationDetailUtilities.notifyInboxRefresh()
        message = "Moved to \(day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))."
        onChange()
    }
}

/// The small upper-case heading the wrap-up's sections use.
struct ReadyHeading: View {
    let title: String

    var body: some View {
        Text(title)
            .font(AppTheme.ScaledFont.caption)
            .fontWeight(.medium)
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .tracking(0.8)
    }
}
