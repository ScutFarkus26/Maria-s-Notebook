//
//  BlockTimePanel.swift
//  Cosmic Daybook
//
//  Block time (Settings › Schedules): keeps lessons out of a stretch of a
//  day. A side panel beside the week on the Mac, a sheet on iPad and
//  iPhone. In order: what's already blocked that day; what it is, with quick
//  picks; who (the whole class, or some children with the person who takes
//  them); no lessons the whole day or from a time to a time; how it repeats;
//  and a sentence saying what Up next will do (`BlockTimeDraft.summary`).
//  Writes go through `SchedulesPageModel` as the Schedules page's do.
//

import SwiftUI

struct BlockTimePanel: View {
    let model: SchedulesPageModel
    let day: Date
    /// What the day already has blocked.
    let existing: [SchedulesSettingsWeek.Entry]
    /// The day's lesson times, for The whole day.
    let dayTimes: UpNextLedger.DayTimes
    let students: [CDStudent]
    let onClose: () -> Void

    @State private var draft: BlockTimeDraft
    @State private var withWhom: With = .none
    @State private var newPersonName = ""
    @State private var showingChildren = false

    /// Who takes some children: a person's lane, or someone new.
    enum With: Hashable {
        case none
        case lane(UUID)
        case someoneNew
    }

    init(
        model: SchedulesPageModel, day: Date, existing: [SchedulesSettingsWeek.Entry],
        dayTimes: UpNextLedger.DayTimes, students: [CDStudent], onClose: @escaping () -> Void
    ) {
        self.model = model
        self.day = day
        self.existing = existing
        self.dayTimes = dayTimes
        self.students = students
        self.onClose = onClose
        _draft = State(initialValue: BlockTimeDraft(day: day, calendar: model.calendar))
    }

    /// The people whose lanes can take a group: everyone but the guide, and
    /// no lane hidden from the page.
    private var people: [TimetableLaneSnapshot] {
        model.shownLanes.filter { $0.kind == .person && !$0.isGuide }
    }

    private var chosenNames: [String] {
        students.filter { $0.id.map(draft.childIDs.contains) ?? false }.map(\.shortName)
    }

    private var canAdd: Bool {
        guard draft.canAdd else { return false }
        switch draft.who {
        case .wholeClass: return UpNextClassDay.classLane(in: model.context) != nil
        case .someChildren:
            switch withWhom {
            case .none: return false
            case .lane: return true
            case .someoneNew: return !newPersonName.trimmed().isEmpty
            }
        }
    }

    private var dayText: String { day.formatted(.dateTime.weekday(.wide).month(.wide).day()) }

    var body: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Block Time").font(.title3.weight(.bold))
                    Text(dayText).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close", systemImage: "xmark", action: onClose)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)
            Divider()
            ScrollView { form.padding(16) }
            Divider()
            HStack {
                Spacer()
                Button("Cancel", action: onClose)
                Button("Add Block", action: add)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canAdd)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .background(.background)
        #else
        NavigationStack {
            ScrollView { form.padding() }
                .navigationTitle("Block Time")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", action: onClose)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add", action: add).disabled(!canAdd)
                    }
                }
        }
        #endif
    }

}

// MARK: - The form

extension BlockTimePanel {

    var form: some View {
        VStack(alignment: .leading, spacing: 18) {
            #if os(iOS)
            Text(dayText).font(.headline)
            #endif
            alreadyBlocked
            whatSection
            whoSection
            whenSection
            repeatsSection
            Text(draft.summary(day: day, childNames: chosenNames, calendar: model.calendar))
                .font(.callout.weight(.semibold))
                .foregroundStyle(draft.problem == nil ? Color.green : .orange)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    (draft.problem == nil ? Color.green : .orange).opacity(0.1),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
        }
        .onChange(of: draft.who) { _, who in
            if who == .someChildren, withWhom == .none { withWhom = people.first.map { .lane($0.id) } ?? .someoneNew }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.bold))
            .textCase(.uppercase)
            .foregroundStyle(.secondary)
    }

    private var alreadyBlocked: some View {
        VStack(alignment: .leading, spacing: 5) {
            heading("Already blocked that day")
            if existing.isEmpty {
                Text("Nothing yet.").font(.callout).foregroundStyle(.secondary)
            }
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 5) {
                ForEach(existing) { entry in
                    GridRow {
                        Text(entry.timeText)
                            .font(.callout.weight(.semibold).monospacedDigit())
                            .fixedSize()
                        Text(entry.who.isEmpty ? entry.title : "\(entry.title) · \(entry.who)")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    private var whatSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("What is it?")
            TextField("What is it?", text: $draft.title, prompt: Text("Assembly"))
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
            FlowLayout(spacing: 6) {
                ForEach(BlockTimeDraft.quickPicks, id: \.self) { pick in
                    let isOn = draft.title.trimmed().caseInsensitiveCompare(pick) == .orderedSame
                    Button(pick) { draft.title = pick }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                        .tint(isOn ? .accentColor : .secondary)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
    }

    private var whoSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("Who")
            Picker("Who", selection: $draft.who) {
                Text("Whole class").tag(BlockTimeDraft.Who.wholeClass)
                Text("Some children…").tag(BlockTimeDraft.Who.someChildren)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if draft.who == .someChildren {
                Text(chosenNames.isEmpty ? "No children chosen" : chosenNames.joined(separator: ", "))
                    .font(.callout)
                    .foregroundStyle(chosenNames.isEmpty ? .secondary : .primary)
                Button("Choose Children…") { showingChildren = true }
                    .popover(isPresented: $showingChildren) {
                        StudentPickerPopover(
                            students: students, selectedIDs: $draft.childIDs, onDone: { showingChildren = false },
                            allowsCreatingStudents: false
                        )
                    }
                Picker("With", selection: $withWhom) {
                    ForEach(people) { person in
                        Text(person.name).tag(With.lane(person.id))
                    }
                    Text("Someone new…").tag(With.someoneNew)
                }
                if withWhom == .someoneNew {
                    TextField("Their name", text: $newPersonName, prompt: Text("Their name"))
                        .textFieldStyle(.roundedBorder)
                }
            }
        }
    }

    private var whenSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("No lessons during")
            radio("The whole day", isOn: draft.wholeDay) { draft.wholeDay = true }
            radio("This time on that day", isOn: !draft.wholeDay) { draft.wholeDay = false }
            if !draft.wholeDay {
                HStack(spacing: 8) {
                    DatePicker("From", selection: minuteBinding(\.from), displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .classroomClock()
                    Text("to").foregroundStyle(.secondary)
                    DatePicker("To", selection: minuteBinding(\.to), displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .classroomClock()
                    if draft.length > 0 {
                        Text(ScheduleBlockSheet.lengthText(draft.length))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                .padding(.leading, 26)
            }
        }
    }

    private func radio(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label {
                Text(title).foregroundStyle(.primary)
            } icon: {
                Image(systemName: isOn ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(isOn ? Color.accentColor : .secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var repeatsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("Repeats")
            Picker("Repeats", selection: $draft.repeats) {
                ForEach(BlockTimeDraft.Repeats.allCases) { repeats in
                    Text(repeats.label).tag(repeats)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            if draft.repeats == .everyWeek {
                HStack(spacing: 6) {
                    ForEach(Weekday.schoolDays) { weekday in
                        let isOn = draft.weekdays.contains(weekday)
                        Button {
                            if isOn { draft.weekdays.remove(weekday) } else { draft.weekdays.insert(weekday) }
                        } label: {
                            Text(weekday.shortName)
                                .font(AppTheme.ScaledFont.captionSemibold)
                                .frame(maxWidth: .infinity, minHeight: 28)
                        }
                        .buttonStyle(.bordered)
                        .tint(isOn ? .accentColor : .secondary)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
            }
        }
    }

    private func minuteBinding(_ part: WritableKeyPath<BlockTimeDraft, Int>) -> Binding<Date> {
        Binding(
            get: {
                let minute = draft[keyPath: part]
                return model.calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day) ?? day
            },
            set: { draft[keyPath: part] = TimetableDay.minute(of: $0, calendar: model.calendar) }
        )
    }

    // MARK: - Adding

    private func add() {
        guard canAdd, let laneID = laneForBlock() else { return }
        let values = draft.values(times: dayTimes, studentOrder: students.compactMap(\.id))
        let saved: Bool
        switch draft.write(on: day, calendar: model.calendar) {
        case .oneDay(let date):
            saved = model.addOneOff(values, laneID: laneID, on: date)
        case .weekly(let weekdays, let from):
            saved = model.addBlock(values, laneID: laneID, on: weekdays, from: from)
        }
        // On failure the save alert says so and the panel stays open.
        if saved { onClose() }
    }

    /// The lane the block goes in: our class's room for the whole class, the
    /// person who takes them for some children (made first when new). Up
    /// next reads children away only from a person's lane.
    private func laneForBlock() -> UUID? {
        switch draft.who {
        case .wholeClass:
            return UpNextClassDay.classLane(in: model.context)?.id
        case .someChildren:
            switch withWhom {
            case .none: return nil
            case .lane(let id): return id
            case .someoneNew:
                let name = newPersonName.trimmed()
                guard model.addPerson(named: name) else { return nil }
                return model.personLanes.last { $0.name.trimmed() == name && !$0.isGuide }?.id
            }
        }
    }
}
