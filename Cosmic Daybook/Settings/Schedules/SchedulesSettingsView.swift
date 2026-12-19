//
//  SchedulesSettingsView.swift
//  Cosmic Daybook
//
//  Settings › Schedules (plan "Up next running list", step 1; redrawn
//  2026-12-19 as the week): the school day Up next fits lessons into, then
//  the week as five day columns. When lessons start, clean-up (no lesson
//  starts after it) and how long a lesson lasts; below, each school day's
//  blocks (our class's own dashed, other teachers' groups in their lane's
//  color, a change for one date in orange) and the lesson time it has left.
//  Block time adds one, in a side panel beside the week on the Mac and a
//  sheet on iPad and iPhone. Times move by themselves; nothing is dragged.
//
//  The day's times and the lesson length are Up next's (`UpNextLedger`, as
//  records); the blocks are Schedules' own, written through
//  `SchedulesPageModel` and `TimetableService` as the Schedules page writes them.
//

import CoreData
import SwiftUI

struct SchedulesSettingsView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dependencies) private var dependencies
    @Environment(SaveCoordinator.self) private var saveCoordinator
    @Environment(\.isSampleClassroom) private var isSampleClassroom
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    @State private var times = UpNextLedger.DayTimes.standard
    @State private var length = UpNextLedger.standardLength
    @State private var missing: [String] = []
    @State private var dayChanges: [DayChange] = []
    @State private var pageModel: SchedulesPageModel?
    @State private var selectedDay: Date?
    @State private var showingPanel = false
    @State private var editing: EditRequest?
    @State private var showingSchedulesPage = false

    /// A block opened from the week.
    struct EditRequest: Identifiable {
        let id = UUID()
        let mode: ScheduleBlockSheet.Mode
    }

    /// One day with times of its own.
    struct DayChange: Identifiable, Hashable {
        let day: Date
        let times: UpNextLedger.DayTimes
        var id: Date { day }
    }

    private var ledger: UpNextLedger {
        (isSampleClassroom ? UpNextLedger.sampleClass : .synced).withRecords(in: viewContext)
    }

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: SettingsStyle.groupSpacing) {
                    if !isCompact { SettingsCategoryHeader(category: .schedules) }
                    SettingsGroup(.schoolDay, footer: "Up next fits lessons around everything on this page. "
                        + "Times move by themselves; you never drag.") {
                        schoolDay
                    }
                    SettingsGroup(.weeklyBlocks, footer: "Our class's blocks, the groups other teachers take "
                        + "children to, and changes for one date. Lessons step around them. Your assistant's "
                        + "Schedule tab shows them too.") {
                        week
                    }
                    Button {
                        showingSchedulesPage = true
                    } label: {
                        Label("See the week's schedules", systemImage: "rectangle.split.3x1")
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: 980, alignment: .leading)
                .padding(.horizontal, isCompact ? AppTheme.Spacing.medium : AppTheme.Spacing.large)
                .padding(.vertical, AppTheme.Spacing.medium)
                .frame(maxWidth: .infinity)
            }
            #if os(macOS)
            if showingPanel, let pageModel, let day = selectedDay {
                Divider()
                blockTimePanel(model: pageModel, day: day)
                    .frame(width: 360)
                    .transition(.move(edge: .trailing))
            }
            #endif
        }
        .animation(.easeInOut(duration: 0.2), value: showingPanel)
        .onAppear(perform: load)
        .onReceive(SchedulesPageModel.inputChanges()) { _ in
            pageModel?.scheduleReload()
        }
        .onChange(of: dependencies.roster.enrolled) { _, students in
            pageModel?.studentNames = SchedulesView.names(students)
        }
        #if os(iOS)
        .sheet(isPresented: $showingPanel) {
            if let pageModel, let day = selectedDay {
                blockTimePanel(model: pageModel, day: day)
            }
        }
        #endif
        .sheet(item: $editing) { request in
            if let pageModel {
                ScheduleBlockSheet(mode: request.mode, model: pageModel, students: dependencies.roster.enrolled)
                    .onDisappear(perform: load)
            }
        }
        .sheet(isPresented: $showingSchedulesPage) {
            NavigationStack {
                SchedulesView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showingSchedulesPage = false }
                        }
                    }
            }
            #if os(macOS)
            .frame(minWidth: 900, minHeight: 640)
            #endif
            .largeSheetSizing()
            .onDisappear(perform: load)
        }
    }

    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private func blockTimePanel(model: SchedulesPageModel, day: Date) -> some View {
        let column = columns.first { $0.day == day }
        return BlockTimePanel(
            model: model, day: day, existing: column?.entries ?? [], dayTimes: ledger.dayTimes(on: day),
            students: dependencies.roster.enrolled,
            onClose: {
                showingPanel = false
                load()
            }
        )
        // A new day picked while the panel is open starts a new block.
        .id(day)
    }

    // MARK: - The school day

    private var schoolDay: some View {
        VStack(alignment: .leading, spacing: 10) {
            DatePicker("Lessons start", selection: timeBinding(\.start), displayedComponents: .hourAndMinute)
            DatePicker(
                "Clean-up (Up next starts lessons before it)", selection: timeBinding(\.cleanUp),
                displayedComponents: .hourAndMinute
            )
            Stepper("A lesson lasts \(length) min", value: lengthBinding, in: 10...90, step: 5)
            Text("Claude can suggest a different length for a lesson, and you can change it on the lesson.")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func timeBinding(_ part: WritableKeyPath<UpNextLedger.DayTimes, Int>) -> Binding<Date> {
        Binding(
            get: { SchedulesSettingsTime.date(minute: times[keyPath: part]) },
            set: { date in
                var changed = times
                changed[keyPath: part] = SchedulesSettingsTime.minute(of: date)
                // Lessons have to start before clean-up; anything else is left as it was.
                guard changed.start < changed.cleanUp else { return }
                times = changed
                ledger.setStandardDayTimes(times)
                save("Change the school day")
            }
        )
    }

    private var lengthBinding: Binding<Int> {
        Binding(
            get: { length },
            set: { minutes in
                length = minutes
                ledger.setStandardLength(minutes)
                save("Change the lesson length")
            }
        )
    }

    // MARK: - The week

    /// The week's school days, each with its blocks and the lesson time left.
    private var columns: [SchedulesWeekColumns.Column] {
        guard let pageModel else { return [] }
        let ledger = ledger
        return pageModel.week.map { column in
            let free = SchedulesSettingsWeek.freeMinutes(column.resolved, times: ledger.dayTimes(on: column.day))
            return SchedulesWeekColumns.Column(
                day: column.day,
                entries: column.resolved.isSchoolDay
                    ? SchedulesSettingsWeek.entries(column.resolved, names: pageModel.studentNames) : [],
                freeText: free.map(SchedulesSettingsWeek.freeText) ?? "No school",
                hasOwnTimes: ledger.hasDayChange(on: column.day),
                isSchoolDay: column.resolved.isSchoolDay
            )
        }
    }

    private var week: some View {
        VStack(alignment: .leading, spacing: 12) {
            weekBar
            SchedulesWeekColumns(
                columns: columns, selectedDay: selectedDay,
                lanesByID: pageModel?.lanesByID ?? [:],
                isToday: { pageModel?.isToday($0) ?? false },
                onSelect: { selectedDay = $0 },
                onOpen: open
            )
            WeekKey()
            if let selectedDay {
                SchedulesDayTimesRow(
                    day: selectedDay, times: ledger.dayTimes(on: selectedDay),
                    hasOwnTimes: ledger.hasDayChange(on: selectedDay),
                    onChange: { setDayTimes($0, on: selectedDay) }
                )
            }
            upcomingChanges
            if !missing.isEmpty {
                Button("Add \(SchedulesSettingsTime.list(missing))") {
                    let added = UpNextClassDay.addStandardBlocks(in: viewContext)
                    if added > 0 { save("Add the class's lunch, recess and quiet time") }
                    load()
                }
                .buttonStyle(.bordered)
                Text(SchedulesSettingsTime.standardBlocksLine(missing))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    /// Back a week, on a week, and Block time.
    private var weekBar: some View {
        HStack(spacing: 8) {
            Button { stepWeek(-1) } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel("Last week")
            Text(weekTitle)
                .font(.callout.weight(.semibold))
                .monospacedDigit()
            Button { stepWeek(1) } label: { Image(systemName: "chevron.right") }
                .accessibilityLabel("Next week")
            if pageModel.map({ !$0.isThisWeek }) ?? false {
                Button("This Week") { goToThisWeek() }
                    .controlSize(.small)
            }
            Spacer(minLength: 8)
            Button {
                showingPanel = true
            } label: {
                Label("Block Time", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .disabled(selectedDay == nil || pageModel?.hasLanes != true)
            .help("Keep lessons out of a stretch of the selected day")
        }
        .buttonStyle(.borderless)
    }

    private var weekTitle: String {
        guard let first = columns.first?.day else { return "This week" }
        return "Week of " + first.formatted(.dateTime.month(.abbreviated).day())
    }

    /// Days ahead with times of their own, each with Remove.
    @ViewBuilder
    private var upcomingChanges: some View {
        if !dayChanges.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Days with their own times")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(dayChanges) { change in
                    HStack {
                        Text(change.day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                            .font(.callout.weight(.medium))
                        Text("Lessons \(TimetableDay.clockText(change.times.start)) to "
                            + "\(TimetableDay.clockText(change.times.cleanUp))")
                            .font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button("Remove", role: .destructive) { setDayTimes(nil, on: change.day) }
                            .controlSize(.small)
                    }
                }
            }
        }
    }
}

// MARK: - Loading and saving

extension SchedulesSettingsView {

    private func load() {
        let ledger = ledger
        times = ledger.standardDayTimes
        length = ledger.standardLength
        missing = UpNextClassDay.missingStandardBlocks(in: viewContext)
        dayChanges = SchedulesSettingsTime.upcomingChanges(ledger: ledger, from: Date())
        let isFirstLoad = pageModel == nil
        let model = pageModel ?? SchedulesPageModel(context: viewContext, saveCoordinator: saveCoordinator)
        model.studentNames = SchedulesView.names(dependencies.roster.enrolled)
        model.hiddenLaneIDs = JudaicAddOnSettings.shared.hiddenScheduleLaneIDs(in: viewContext)
        model.mode = .week
        model.reload()
        // On a weekend the week shown is over: open on the week ahead.
        let today = model.calendar.startOfDay(for: model.now())
        if isFirstLoad, !model.week.isEmpty, model.week.allSatisfy({ $0.day < today }) { model.step(1) }
        pageModel = model
        keepSelectionInWeek()
    }

    private func save(_ reason: String) {
        saveCoordinator.save(viewContext, reason: reason)
    }

    /// A block tapped in the week: its sheet, which asks Only This Day or
    /// This Day and After when the block repeats.
    private func open(_ entry: SchedulesSettingsWeek.Entry, on day: Date) {
        selectedDay = day
        let repeats = pageModel?.isRepeating(blockID: entry.block.id) ?? false
        editing = EditRequest(mode: .edit(block: entry.block, day: day, repeats: repeats))
    }

    private func stepWeek(_ direction: Int) {
        pageModel?.step(direction)
        selectedDay = nil
        keepSelectionInWeek()
    }

    private func goToThisWeek() {
        pageModel?.goToToday()
        selectedDay = nil
        keepSelectionInWeek()
    }

    /// The selected day stays in the week shown: today when it's a school
    /// day there, else the week's first school day.
    private func keepSelectionInWeek() {
        let days = pageModel?.week.filter(\.resolved.isSchoolDay).map(\.day) ?? []
        if let selectedDay, days.contains(selectedDay) { return }
        selectedDay = days.first { pageModel?.isToday($0) ?? false } ?? days.first
    }

    /// One day's own start and clean-up, or nil for the usual ones.
    private func setDayTimes(_ times: UpNextLedger.DayTimes?, on day: Date) {
        ledger.setDayTimes(times, on: day, today: Date())
        save(times == nil ? "Remove a day's times" : "Change one day's times")
        load()
    }
}

extension SchedulesPageModel {
    /// The week shown holds today.
    var isThisWeek: Bool {
        let days = Self.weekDays(containing: day, calendar: calendar)
        return days.contains { isToday($0) }
    }
}

/// What the colors in the week mean.
private struct WeekKey: View {
    var body: some View {
        HStack(spacing: 14) {
            key(SchedulesWeekColumns.BlockStyle.classBlock, "Our class")
            key(SchedulesWeekColumns.BlockStyle.group(.indigo), "Other teachers' groups")
            key(SchedulesWeekColumns.BlockStyle.oneDay, "One date only")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func key(_ style: SchedulesWeekColumns.BlockStyle, _ label: String) -> some View {
        HStack(spacing: 5) {
            style.background(RoundedRectangle(cornerRadius: 4))
                .frame(width: 18, height: 11)
            Text(label)
        }
    }
}
