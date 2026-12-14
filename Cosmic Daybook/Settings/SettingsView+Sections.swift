import SwiftUI

// MARK: - SettingsView Panes

extension SettingsView {

    /// One pane per sidebar category. Each card's name comes from `SettingsCopy.Group`.
    @ViewBuilder
    func settingsPaneContent(for category: SettingsCategory) -> some View {
        switch category {
        case .schoolYear:
            schoolYearPane
        case .schoolCalendar:
            PlanningCalendarView()
        case .upNext:
            upNextPane
        case .schedules:
            VStack(alignment: .leading, spacing: SettingsStyle.groupSpacing) {
                WeekSchedulesButton()
                SchedulesSettingsView()
            }
        case .classroom:
            ClassroomSharingView()
                .settingsAnchor(.classroomSharing)
        case .lookAndFeel:
            lookAndFeelPane
        case .addOns:
            AddOnsSettingsView()
        case .intelligence:
            SettingsIntelligencePane()
        case .syncBackup:
            // A grouped form that scrolls itself: SettingsView shows it
            // outside the panes' scroll view (`syncBackupPage`).
            SyncBackupPane()
        }
    }

    // MARK: - School Year

    private var schoolYearPane: some View {
        VStack(spacing: SettingsStyle.groupSpacing) {
            SettingsGroup(.schoolYearStart) {
                SchoolYearStartSettingsView()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            SettingsGroup(
                .daysOff,
                footer: "Planning and attendance skip days off. They're shared with your assistant, " +
                    "so attendance skips them there too."
            ) {
                SchoolCalendarSettingsView()
                    .frame(maxWidth: .infinity)
            }

            SettingsGroup(.newYear) {
                NewSchoolYearSettingsView()
                    .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - Up next

    /// The running list's notes for Claude, then how Up next picks lessons.
    private var upNextPane: some View {
        VStack(spacing: SettingsStyle.groupSpacing) {
            SettingsGroup(
                .notesForClaude,
                footer: "You add these by talking to Claude in chat. Read them here, and delete one when it's done."
            ) {
                UpNextNotesView()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            SettingsGroup(
                .upNext,
                footer: "Shared with your other devices, so each plans the same day."
            ) {
                UpNextHowItPlansView()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            SettingsGroup(
                .meetings,
                footer: "A child's own rhythm, on her page, overrides this. While she's new (her first six weeks, or "
                    + "after a level change) she's met every week when the class meets less often."
            ) {
                MeetingSettingsView()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            SettingsGroup(.upNextExceptions) {
                UpNextExceptionsView()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            SettingsGroup(.upNextSubjects) {
                UpNextSubjectsSettingsView()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            SettingsGroup(.upNextNotALesson) {
                UpNextNotALessonView()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - Look and Feel

    /// How the notebook looks, then the messages it sends.
    private var lookAndFeelPane: some View {
        VStack(spacing: SettingsStyle.groupSpacing) {
            AgeIndicatorsSettingsGroup()

            QuickCaptureButtonSettingsView()

            SettingsGroup(.attendanceEmail) {
                AttendanceEmailSettingsView()
                    .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - Sync and Backup

    /// Sync and backup beside the sidebar: its own grouped form, which
    /// scrolls itself, so it sits outside the panes' scroll view, at a
    /// readable width.
    func syncBackupWidePage(focus: SettingsCopy.Group?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsCategoryHeader(category: .syncBackup)
                .padding(.horizontal, AppTheme.Spacing.large)
                .padding(.top, AppTheme.Spacing.medium)
            SyncBackupPane(focus: focus)
        }
        .frame(maxWidth: Self.formPaneWidth)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// Sync and backup's form: a readable width on the Mac (HIG: Settings),
    /// wider on an iPad, where rows are taller.
    private static var formPaneWidth: CGFloat {
        #if os(macOS)
        return 560
        #else
        return 700
        #endif
    }
}

/// Opens the Schedules page, the sidebar's Schedules until 2026-12-12, from
/// Settings › Schedules.
private struct WeekSchedulesButton: View {
    @State private var isShowing = false

    var body: some View {
        Button {
            isShowing = true
        } label: {
            Label("See the week's schedules", systemImage: "rectangle.split.3x1")
        }
        .buttonStyle(.bordered)
        .sheet(isPresented: $isShowing) {
            NavigationStack {
                SchedulesView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { isShowing = false }
                        }
                    }
            }
            #if os(macOS)
            .frame(minWidth: 900, minHeight: 640)
            #endif
            .largeSheetSizing()
        }
    }
}
