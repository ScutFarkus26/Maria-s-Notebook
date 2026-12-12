import AppIntents
import SwiftUI

// MARK: - Connections Pane

/// Settings › Connections (the `.intelligence` category): Siri, the
/// connections to Calendar and Tide, and on the Mac Claude Desktop.
struct SettingsIntelligencePane: View {
    var body: some View {
        VStack(spacing: SettingsStyle.groupSpacing) {
            SettingsGroup(.siri, footer: siriFooter) {
                siriShortcutsTips
            }

            SettingsGroup(.appleCalendar, collapsible: true) {
                CalendarSyncSettingsView()
                    .frame(maxWidth: .infinity)
            }

            SettingsGroup(.tide, collapsible: true) {
                TideSyncSettingsView()
                    .frame(maxWidth: .infinity)
            }

            SettingsGroup(.albums, footer: "Your teaching albums, read and searched in Lessons.") {
                AlbumsSettingsView()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            #if os(macOS)
            SettingsGroup(.claudeDesktop) {
                ClaudeDesktopSettingsView()
                    .frame(maxWidth: .infinity)
            }
            #endif
        }
    }

    // MARK: - Siri & Shortcuts Tips

    private var siriFooter: String {
        #if os(macOS) || targetEnvironment(macCatalyst)
        "Try these with Siri, ending each with \"in Cosmic Daybook\", or find them in the Shortcuts app. "
            + "No setup needed."
        #else
        "Try these with Siri, or find them in the Shortcuts app. No setup needed."
        #endif
    }

    /// The shipped App Shortcuts (`CosmicDaybookAppShortcuts`) worth teaching:
    /// attendance, observations and presentations.
    private var siriShortcutsTips: some View {
        VStack(alignment: .leading, spacing: 10) {
            #if os(macOS) || targetEnvironment(macCatalyst)
            // SiriTipView is unavailable on macOS and Mac Catalyst; list the phrases as text instead.
            VStack(alignment: .leading, spacing: AppTheme.Spacing.verySmall) {
                Label("\"Mark [student] here\"", systemImage: "mic")
                Label("\"Mark [student] late\"", systemImage: "mic")
                Label("\"Mark [student] absent\"", systemImage: "mic")
                Label("\"Undo attendance\"", systemImage: "mic")
                Label("\"Log an observation about [student]\"", systemImage: "mic")
                Label("\"Mark [lesson] as presented\"", systemImage: "mic")
            }
            .font(.callout)
            .foregroundStyle(.primary)
            #else
            SiriTipView(intent: MarkHereIntent())
            SiriTipView(intent: MarkLateIntent())
            SiriTipView(intent: MarkAbsentIntent())
            SiriTipView(intent: UndoAttendanceIntent())
            SiriTipView(intent: LogObservationIntent())
            SiriTipView(intent: MarkLessonPresentedIntent())
            #endif
        }
        .frame(maxWidth: .infinity)
    }
}
