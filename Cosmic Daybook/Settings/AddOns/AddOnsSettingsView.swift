// AddOnsSettingsView.swift
// Settings › Add-ons (plan "Jewish school add-on", step 1; mockup board 2):
// the Jewish school switch and its parts. Turning one off hides it;
// nothing is deleted.

import CoreData
import SwiftUI

struct AddOnsSettingsView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.notebookDependencies) private var notebookDependencies
    private let settings = JudaicAddOnSettings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsStyle.groupSpacing) {
            Text(
                "Extras for your kind of school. The core app is the same for every Montessori classroom; "
                    + "an add-on only adds things, and turning it off hides them without deleting anything."
            )
            .font(AppTheme.ScaledFont.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)

            SettingsGroup(
                .jewishSchool,
                footer: "Kept in iCloud, so your other devices follow it. Turning a part off hides it; "
                    + "nothing is deleted. Up next's \"away\" warnings work for every teacher either way."
            ) {
                JewishSchoolSwitches(settings: settings)
                if settings.isEnabled, settings.isPartOn(.kodesh) {
                    Divider()
                    KodeshTeacherPicker(settings: settings)
                }
            }

            SettingsGroup(
                .mergedClasses,
                footer: "Kept in iCloud. Off hides it; nothing is deleted. Attendance is the same either way."
            ) {
                MergedClassesCard()
            }
        }
        .task { settings.refreshHebrewData(in: notebookDependencies?.coreDataStack.viewContext ?? viewContext) }
    }
}

/// The main switch and, under it, the four parts.
struct JewishSchoolSwitches: View {
    let settings: JudaicAddOnSettings

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.medium) {
            Toggle(isOn: Binding(get: { settings.isEnabled }, set: { settings.setEnabled($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Jewish school").font(AppTheme.ScaledFont.bodySemibold)
                    Text("Hebrew calendar, parsha and chagim, Hebrew birthdays")
                        .font(AppTheme.ScaledFont.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if settings.isEnabled {
                Divider()
                ForEach(JudaicAddOnFlags.Part.allCases, id: \.self) { part in
                    Toggle(isOn: Binding(
                        get: { settings.isPartOn(part) }, set: { settings.setPart(part, isOn: $0) }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(part.title)
                            Text(part.detail)
                                .font(AppTheme.ScaledFont.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.leading, AppTheme.Spacing.medium)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Which Schedules person lane is the Kodesh teacher, and a way to her
/// blocks and groups, which stay in Schedules' own editor.
struct KodeshTeacherPicker: View {
    let settings: JudaicAddOnSettings
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.appRouter) private var appRouter

    var body: some View {
        let people = KodeshTeacher.candidates(in: viewContext)
        let found = KodeshTeacher.found(among: people, in: viewContext)
        VStack(alignment: .leading, spacing: AppTheme.Spacing.small) {
            Picker("Kodesh teacher", selection: Binding(
                get: { settings.kodeshLaneID }, set: { settings.setKodeshLaneID($0) }
            )) {
                Text(found.map { "\($0.name) (found in Schedules)" } ?? "None").tag(String?.none)
                ForEach(people, id: \.objectID) { lane in
                    Text(lane.name).tag(lane.id?.uuidString)
                }
            }
            Text(people.isEmpty
                ? "Add her as a person in Schedules › Lanes, then pick her here."
                : "Her lane in Schedules, and her groups by day in This week. Her blocks and groups are "
                    + "edited in Schedules.")
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Edit her schedule in Schedules", systemImage: "rectangle.split.3x1") {
                appRouter.navigateTo(.schedules)
            }
        }
        .padding(.leading, AppTheme.Spacing.medium)
    }
}
