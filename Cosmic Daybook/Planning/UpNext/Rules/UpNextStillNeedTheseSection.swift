//
//  UpNextStillNeedTheseSection.swift
//  Cosmic Daybook
//
//  Today's Wrap-up › "Still need these?" (plan "Up next in three layers",
//  step 5): the special cases that stay until turned off, once the weeks set
//  in More rules (`checkInWeeks`, 0 off) have passed since each was added or
//  last kept. Keep starts its clock again; End turns it off from yesterday,
//  as Turn off does. Hidden when none is due. Wrap-up reads the list
//  (`due`) when it reads the rest, since a section with no rows never
//  appears to load itself.
//

import CoreData
import SwiftUI

struct UpNextStillNeedTheseSection: View {
    let due: [UpNextException]
    let today: Date
    /// After Keep or End: Wrap-up reads again.
    let onChange: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator
    @State private var roster: [UpNextExceptionChild] = []
    @State private var failed = false

    private var calendar: Calendar { AppCalendar.shared }

    /// The special cases "Still need these?" asks about on `today`.
    static func due(today: Date, context: NSManagedObjectContext) -> [UpNextException] {
        let weeks = UpNextSettingsStore.current.checkInWeeks
        guard weeks > 0 else { return [] }
        let calendar = AppCalendar.shared
        let day = calendar.startOfDay(for: today)
        return UpNextLedger.synced.forClass(of: context).withRecords(in: context).exceptions.filter {
            !$0.hasEnded(before: day, calendar: calendar)
                && $0.needsCheckIn(today: day, weeks: weeks, calendar: calendar)
        }
    }

    var body: some View {
        if !due.isEmpty {
            Section {
                ForEach(due) { row($0) }
                if failed {
                    Text("Couldn't save the change. Try again.")
                        .font(AppTheme.ScaledFont.callout)
                        .foregroundStyle(.red)
                }
            } header: {
                ReadyHeading(title: "Still need these?")
            } footer: {
                Text("Special cases that stay until you turn them off. Keep asks again in a few weeks.")
            }
            .onAppear { roster = UpNextExceptionChild.roster(in: viewContext) }
        }
    }

    private func row(_ exception: UpNextException) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 10) {
                words(exception)
                Spacer(minLength: 8)
                buttons(exception)
            }
            VStack(alignment: .leading, spacing: 8) {
                words(exception)
                buttons(exception)
            }
        }
        .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
    }

    private func words(_ exception: UpNextException) -> some View {
        Text(exception.sentence(names: name, today: today))
            .font(AppTheme.ScaledFont.callout)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func buttons(_ exception: UpNextException) -> some View {
        HStack(spacing: 8) {
            Button("End") { end(exception) }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .accessibilityLabel("End: \(exception.sentence(names: name, today: today))")
            Button("Keep") { keep(exception) }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: 44)
                .accessibilityLabel("Keep: \(exception.sentence(names: name, today: today))")
        }
        .controlSize(.small)
        .fixedSize()
    }

    private func name(_ id: String) -> String {
        roster.first { $0.id.caseInsensitiveCompare(id) == .orderedSame }?.name ?? "A child"
    }

    private func keep(_ exception: UpNextException) {
        var copy = exception
        copy.keptOn = UpNextLedger.dayString(calendar.startOfDay(for: today))
        save(copy)
    }

    /// Off from yesterday, as Turn off does: kept under Ended for 30 days.
    private func end(_ exception: UpNextException) {
        var copy = exception
        let day = calendar.startOfDay(for: today)
        copy.endedOn = UpNextLedger.dayString(calendar.date(byAdding: .day, value: -1, to: day) ?? day)
        save(copy)
    }

    private func save(_ exception: UpNextException) {
        UpNextLedger.synced.forClass(of: viewContext).withRecords(in: viewContext).saveException(exception)
        failed = viewContext.hasChanges && !saveCoordinator.save(viewContext, reason: "Up next check-in")
        onChange()
    }
}
