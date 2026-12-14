//
//  SchedulesSettingsView.swift
//  Cosmic Daybook
//
//  Settings › Schedules (plan "Up next running list", step 1): the school
//  day Up next fits lessons into. When lessons start, clean-up (no lesson
//  starts after it) and how long a lesson lasts; our class's weekly blocks
//  and the groups other teachers take the children to; and the changes for
//  one day. Times move by themselves from these; nothing is dragged.
//
//  The day's times and the lesson length are Up next's (`UpNextLedger`, as
//  records); the blocks are Schedules' own, added through the same sheet the
//  Schedules page uses.
//

import CoreData
import SwiftUI

struct SchedulesSettingsView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dependencies) private var dependencies
    @Environment(SaveCoordinator.self) private var saveCoordinator

    @State private var times = UpNextLedger.DayTimes.standard
    @State private var length = UpNextLedger.standardLength
    @State private var rows: [UpNextClassDay.WeeklyRow] = []
    @State private var missing: [String] = []
    @State private var offersAdolescentTurn = false
    @State private var dayChanges: [DayChange] = []
    @State private var pageModel: SchedulesPageModel?
    @State private var addingBlock: BlockRequest?
    @State private var changeDay = Date()
    @State private var changeTimes = UpNextLedger.DayTimes.standard

    /// A block sheet asked for.
    struct BlockRequest: Identifiable {
        let id = UUID()
        let mode: ScheduleBlockSheet.Mode
    }

    /// One day with times of its own.
    struct DayChange: Identifiable, Hashable {
        let day: Date
        let times: UpNextLedger.DayTimes
        var id: Date { day }
    }

    @Environment(\.isSampleClassroom) private var isSampleClassroom

    private var ledger: UpNextLedger {
        (isSampleClassroom ? UpNextLedger.sampleClass : .synced).withRecords(in: viewContext)
    }

    var body: some View {
        VStack(spacing: SettingsStyle.groupSpacing) {
            SettingsGroup(.schoolDay, footer: "Up next fits lessons around everything on this page. "
                + "Times move by themselves; you never drag.") {
                schoolDay
            }
            SettingsGroup(.weeklyBlocks, footer: "Our class's blocks, and the groups other teachers take "
                + "children to. Lessons step around both. Your assistant's Schedule tab shows them too.") {
                weekly
            }
            SettingsGroup(.oneDayChanges, footer: "Usually you just tell Claude: \"start at 9 today\", "
                + "\"clean up at 2:30, science day\". Each change goes away after its day.") {
                oneDay
            }
        }
        .onAppear(perform: load)
        .sheet(item: $addingBlock) { request in
            if let pageModel {
                ScheduleBlockSheet(mode: request.mode, model: pageModel, students: dependencies.roster.enrolled)
                    .onDisappear(perform: load)
            }
        }
    }

    // MARK: - The school day

    private var schoolDay: some View {
        VStack(alignment: .leading, spacing: 10) {
            DatePicker("Lessons start", selection: timeBinding(\.start), displayedComponents: .hourAndMinute)
            DatePicker(
                "Clean-up (no lesson starts after)", selection: timeBinding(\.cleanUp),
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

    // MARK: - Every week

    private var weekly: some View {
        VStack(alignment: .leading, spacing: 8) {
            if rows.isEmpty {
                Text("No weekly blocks yet.").foregroundStyle(.secondary)
            }
            ForEach(rows) { row in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.title).font(.callout.weight(.medium))
                        Text(row.who).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(row.timeText).font(.callout.monospacedDigit())
                        Text(row.daysText).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
                Divider()
            }
            HStack(spacing: 12) {
                if !missing.isEmpty {
                    Button("Add \(SchedulesSettingsTime.list(missing))") {
                        let added = UpNextClassDay.addStandardBlocks(in: viewContext)
                        if added > 0 { save("Add the class's lunch, recess and quiet time") }
                        load()
                    }
                    .buttonStyle(.borderedProminent)
                }
                Button("Add a Block") {
                    addingBlock = BlockRequest(
                        mode: .new(laneID: UpNextClassDay.classLane(in: viewContext)?.id, weekday: .monday)
                    )
                }
                .disabled(pageModel?.hasLanes != true)
            }
            if !missing.isEmpty {
                Text(SchedulesSettingsTime.standardBlocksLine(missing))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if offersAdolescentTurn {
                Button("Add the Adolescents' Math Time") {
                    let added = UpNextClassDay.addAdolescentTurn(adolescentIDs: adolescentIDs, in: viewContext)
                    if added > 0 { save("Add the adolescents' math and geometry time") }
                    load()
                }
                Text("Tuesday and Thursday 10:15–11:00 in the adolescent room, with you teaching. Up next gives "
                    + "the adolescents their Math and Geometry on those days and fits their lessons in first. "
                    + "Change it later on the Schedules page.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - This day only

    private var oneDay: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(dayChanges) { change in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(change.day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                            .font(.callout.weight(.medium))
                        Text("Lessons from \(TimetableDay.clockText(change.times.start)), "
                            + "clean-up at \(TimetableDay.clockText(change.times.cleanUp))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Remove", role: .destructive) {
                        ledger.setDayTimes(nil, on: change.day, today: Date())
                        save("Remove a day's times")
                        load()
                    }
                    .controlSize(.small)
                }
                Divider()
            }
            DatePicker("Day", selection: $changeDay, in: Date()..., displayedComponents: .date)
            DatePicker(
                "Lessons start", selection: changeTimeBinding(\.start), displayedComponents: .hourAndMinute
            )
            DatePicker("Clean-up", selection: changeTimeBinding(\.cleanUp), displayedComponents: .hourAndMinute)
            HStack {
                Button("Change That Day") {
                    ledger.setDayTimes(changeTimes, on: changeDay, today: Date())
                    save("Change one day's times")
                    load()
                }
                .disabled(changeTimes.start >= changeTimes.cleanUp)
                .help("Lessons have to start before clean-up")
                Button("Add a Block on That Day") {
                    addingBlock = BlockRequest(
                        mode: .oneOff(laneID: UpNextClassDay.classLane(in: viewContext)?.id, day: changeDay)
                    )
                }
                .disabled(pageModel?.hasLanes != true)
            }
        }
    }

    private func changeTimeBinding(_ part: WritableKeyPath<UpNextLedger.DayTimes, Int>) -> Binding<Date> {
        Binding(
            get: { SchedulesSettingsTime.date(minute: changeTimes[keyPath: part]) },
            set: { changeTimes[keyPath: part] = SchedulesSettingsTime.minute(of: $0) }
        )
    }

    // MARK: - Loading and saving

    private func load() {
        let ledger = ledger
        times = ledger.standardDayTimes
        length = ledger.standardLength
        changeTimes = times
        let names = SchedulesView.names(dependencies.roster.enrolled)
        rows = UpNextClassDay.weeklyRows(in: viewContext, names: names, on: Date())
        missing = UpNextClassDay.missingStandardBlocks(in: viewContext)
        offersAdolescentTurn = UpNextClassDay.offersAdolescentTurn(adolescentIDs: adolescentIDs, in: viewContext)
        dayChanges = SchedulesSettingsTime.upcomingChanges(ledger: ledger, from: Date())
        let model = pageModel ?? SchedulesPageModel(context: viewContext, saveCoordinator: saveCoordinator)
        model.studentNames = names
        model.reload()
        pageModel = model
    }

    /// The enrolled adolescents' ids, for their default lesson time.
    private var adolescentIDs: [String] {
        dependencies.roster.enrolled.filter { $0.level == .adolescent }.compactMap { $0.id?.uuidString }
    }

    private func save(_ reason: String) {
        saveCoordinator.save(viewContext, reason: reason)
    }
}

/// The small conversions Settings › Schedules makes.
enum SchedulesSettingsTime {
    /// Today at `minute` after midnight, for a time picker.
    static func date(minute: Int, calendar: Calendar = AppCalendar.shared) -> Date {
        calendar.date(byAdding: .minute, value: minute, to: calendar.startOfDay(for: Date())) ?? Date()
    }

    static func minute(of date: Date, calendar: Calendar = AppCalendar.shared) -> Int {
        TimetableDay.minute(of: date, calendar: calendar)
    }

    /// "lunch, recess and quiet time".
    static func list(_ titles: [String]) -> String {
        let lower = titles.map { $0.lowercased() }
        guard lower.count > 1 else { return lower.first ?? "" }
        return lower.dropLast().joined(separator: ", ") + " and " + (lower.last ?? "")
    }

    /// The line under the Add button, naming only the blocks it adds:
    /// "Quiet time 1:00–1:30, Monday to Friday. Change it later on the
    /// Schedules page." It used to name all three whatever was missing.
    static func standardBlocksLine(_ missing: [String]) -> String {
        let blocks = UpNextClassDay.standardBlocks.filter { missing.contains($0.title) }
        let parts = blocks.enumerated().map { index, block in
            let title = index == 0 ? block.title : block.title.lowercased()
            let range = "\(TimetableDay.clockText(block.start))–\(TimetableDay.clockText(block.start + block.length))"
            return "\(title) \(range)"
        }
        guard let last = parts.last else { return "" }
        let named = parts.count > 1 ? parts.dropLast().joined(separator: ", ") + " and " + last : last
        let them = parts.count > 1 ? "them" : "it"
        return named + ", Monday to Friday. Change \(them) later on the Schedules page."
    }

    /// The days from `day` on with times of their own, in order.
    @MainActor
    static func upcomingChanges(ledger: UpNextLedger, from day: Date) -> [SchedulesSettingsView.DayChange] {
        let today = UpNextLedger.dayString(day)
        return ledger.stamped(UpNextLedger.dayTimesKey)
            .filter { $0.key != UpNextLedger.everyScope && $0.key >= today }
            .compactMap { scope, value in
                guard let date = UpNextLedger.day(from: scope),
                      let times = UpNextLedger.DayTimes(value: value.value) else { return nil }
                return SchedulesSettingsView.DayChange(day: date, times: times)
            }
            .sorted { $0.day < $1.day }
    }
}
