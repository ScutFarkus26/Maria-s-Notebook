// MeetingSettingsView.swift
// Settings › Up next › Meetings (plan "Meetings at times", Danny 2026-12-13:
// "I would like to meet with every child once every two weeks. This should
// be adjustable in settings."): how often the class is met, how long a
// meeting lasts, and how Up next books the children due.

import SwiftUI

struct MeetingSettingsView: View {
    @State private var classDays = MeetingSettings.classDays

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Meet with every child", selection: $classDays) {
                ForEach(MeetingSettings.classChoices, id: \.self) { days in
                    Text(MeetingRhythm.words(schoolDays: days)).tag(days)
                }
            }
            .onChange(of: classDays) { _, new in
                SyncedPreferencesStore.shared.set(new, forKey: MeetingSettings.classDaysKey)
            }
            LabeledContent("A meeting lasts", value: "\(MeetingSettings.lengthMinutes) minutes")
            Text(
                "Up next books each child who is due for a meeting into a free gap in the day, without "
                    + "moving a lesson. Once she is overdue, her meeting holds its 10 minutes and the "
                    + "lessons are planned around it. Give a meeting a time and it stays there."
            )
            .font(AppTheme.ScaledFont.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: SyncedPreferencesStore.syncedPreferencesDidChange)) { _ in
            let stored = MeetingSettings.classDays
            if stored != classDays { classDays = stored }
        }
    }
}
