// MergedClassesCard.swift
// Settings › Add-ons › Merged classes (plan "Merged classes add-on"): the
// switch and, when it's on, the other class, the teacher's times with them,
// the subjects Up next plans for them, the lesson group size, and the upper
// children who join sometimes. Every change saves through
// `MergedClassesAddOn.shared`, which keeps it in iCloud. Attendance never
// reads any of it.

import CoreData
import SwiftUI

struct MergedClassesCard: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.notebookDependencies) private var notebookDependencies
    private let addOn = MergedClassesAddOn.shared
    @State private var showingJoiners = false

    private var context: NSManagedObjectContext {
        notebookDependencies?.coreDataStack.viewContext ?? viewContext
    }

    var body: some View {
        let current = addOn.current
        VStack(alignment: .leading, spacing: AppTheme.Spacing.medium) {
            Toggle(isOn: Binding(get: { current.isOn }, set: { addOn.setEnabled($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Merged classes").font(AppTheme.ScaledFont.bodySemibold)
                    Text("Plan lessons for another class during your time with them")
                        .font(AppTheme.ScaledFont.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if current.isOn {
                Divider()
                details(current.settings)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task { addOn.refreshSignals(in: context, force: true) }
    }

    @ViewBuilder
    private func details(_ settings: MergedClassesSettings) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.medium) {
            Picker("The other class", selection: Binding(
                get: { settings.level },
                set: { level in edit { $0.otherLevel = level.rawValue } }
            )) {
                ForEach(CDStudent.Level.allCases.filter { $0 != .upper }, id: \.self) { level in
                    Text(level.title).tag(level)
                }
            }

            timesSection(settings)
            subjectsSection(settings)

            Stepper(
                value: Binding(get: { settings.groupSize }, set: { size in edit { $0.groupSize = size } }),
                in: MergedClassesSettings.groupSizeRange
            ) {
                Text("Lesson group size: about \(settings.groupSize)")
            }

            joinersSection(settings)
        }
        .padding(.leading, AppTheme.Spacing.medium)
    }

    // MARK: Times

    private func timesSection(_ settings: MergedClassesSettings) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.small) {
            Text("Your times with them").font(AppTheme.ScaledFont.bodySemibold)
            if settings.times.isEmpty {
                Text("No times yet. Up next plans nothing for them until you add one.")
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(sortedTimes(settings)) { time in
                MergedClassesTimeRow(time: time) { changed in
                    edit { settings in
                        if let index = settings.times.firstIndex(where: { $0.id == time.id }) {
                            settings.times[index] = changed
                        }
                    }
                } onDelete: {
                    edit { $0.times.removeAll { $0.id == time.id } }
                }
            }
            Button("Add a time", systemImage: "plus") {
                edit { settings in
                    let last = sortedTimes(settings).last
                    settings.times.append(MergedClassesSettings.Time(
                        weekday: last.map { Self.nextSchoolDay(after: $0.weekday) } ?? "Tuesday",
                        start: last?.start ?? 10 * 60 + 15,
                        length: last?.length ?? 45
                    ))
                }
            }
        }
    }

    private func sortedTimes(_ settings: MergedClassesSettings) -> [MergedClassesSettings.Time] {
        settings.times.sorted {
            (MergedClassesSettings.order($0.weekday), $0.start) < (MergedClassesSettings.order($1.weekday), $1.start)
        }
    }

    private static func nextSchoolDay(after weekday: String) -> String {
        let days = MergedClassesSettings.schoolWeekdays
        guard let index = days.firstIndex(of: weekday) else { return days[0] }
        return days[(index + 2) % days.count]
    }

    // MARK: Subjects

    private func subjectsSection(_ settings: MergedClassesSettings) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.small) {
            Text("Subjects Up next plans for them").font(AppTheme.ScaledFont.bodySemibold)
            FlowLayout(spacing: 6) {
                ForEach(UpNextSubject.allCases, id: \.self) { subject in
                    let isOn = settings.subjects.contains(subject)
                    Button {
                        edit { settings in
                            var subjects = settings.subjects
                            if isOn { subjects.remove(subject) } else { subjects.insert(subject) }
                            // At least one subject stays on.
                            if !subjects.isEmpty { settings.subjects = subjects }
                        }
                    } label: {
                        Text(subject.title)
                            .font(.callout)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(isOn ? Garden.accent.opacity(0.18) : Garden.paper, in: Capsule())
                            .overlay(Capsule().strokeBorder(isOn ? Garden.accent : Color.secondary.opacity(0.3)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
    }

    // MARK: Joins sometimes

    private func joinersSection(_ settings: MergedClassesSettings) -> some View {
        let upper = DataQueryService(context: context).fetchAllStudents(excludeWithdrawn: true)
            .filter { $0.level == .upper }
        let chosen = upper.filter { student in
            student.id.map { settings.joinsSometimes.contains($0.uuidString.uppercased()) } ?? false
        }
        return VStack(alignment: .leading, spacing: AppTheme.Spacing.small) {
            Text("Upper elementary children who join sometimes").font(AppTheme.ScaledFont.bodySemibold)
            Text(chosen.isEmpty
                ? "None. A child here joins a lesson in your time with them when she's due for the same lesson."
                : chosen.map(\.shortName).joined(separator: ", "))
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Choose Children…") { showingJoiners = true }
                .disabled(upper.isEmpty)
                .popover(isPresented: $showingJoiners) {
                    StudentPickerPopover(
                        students: upper,
                        selectedIDs: Binding(
                            get: { Set(chosen.compactMap(\.id)) },
                            set: { ids in edit { $0.joinsSometimes = Set(ids.map { $0.uuidString.uppercased() }) } }
                        ),
                        onDone: { showingJoiners = false },
                        allowsCreatingStudents: false
                    )
                }
        }
    }

    // MARK: Saving

    /// Changes the settings as they stand and saves them.
    private func edit(_ change: (inout MergedClassesSettings) -> Void) {
        var settings = addOn.current.settings
        change(&settings)
        addOn.save(settings)
    }
}

/// One of the teacher's weekly times with the other class: the day, when it
/// starts and how long it lasts.
private struct MergedClassesTimeRow: View {
    let time: MergedClassesSettings.Time
    let onChange: (MergedClassesSettings.Time) -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: AppTheme.Spacing.small) {
            Picker("Day", selection: Binding(get: { time.weekday }, set: { day in
                var changed = time
                changed.weekday = day
                onChange(changed)
            })) {
                ForEach(MergedClassesSettings.schoolWeekdays, id: \.self) { day in
                    Text(day).tag(day)
                }
            }
            .labelsHidden()
            .fixedSize()

            Stepper(
                value: Binding(get: { time.start }, set: { start in
                    onChange(MergedClassesSettings.Time(
                        id: time.id, weekday: time.weekday, start: start, length: time.length
                    ))
                }),
                in: MergedClassesSettings.Time.startRange,
                step: 5
            ) {
                Text(MergedClassesSettings.rangeText(time)).monospacedDigit()
            }
            .accessibilityLabel("Starts at \(MergedClassesSettings.clock(time.start))")

            Stepper(
                value: Binding(get: { time.length }, set: { length in
                    onChange(MergedClassesSettings.Time(
                        id: time.id, weekday: time.weekday, start: time.start, length: length
                    ))
                }),
                in: MergedClassesSettings.Time.lengthRange,
                step: 5
            ) {
                Text("\(time.length) min").monospacedDigit()
            }
            .accessibilityLabel("Lasts \(time.length) minutes")

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Remove \(time.weekday) \(MergedClassesSettings.rangeText(time))")
        }
    }
}
