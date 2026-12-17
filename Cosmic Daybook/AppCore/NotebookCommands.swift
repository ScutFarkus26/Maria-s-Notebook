//
//  NotebookCommands.swift
//  Cosmic Daybook
//
//  The app's menu bar: File import/export, the Classroom and Go menus, and
//  Help. Key-window-targeted items live in AppCommands.swift; this composes
//  them in menu order (the Album menu went with the album reader, 2026-12-11).
//

import OSLog
import SwiftUI

struct NotebookCommands: Commands {
    private static let logger = Logger.app_

    let appRouter: AppRouter
    let notebookOpener: NotebookOpener

    /// Nil while the notebook's stores are still opening: the items that
    /// need it wait, disabled.
    private var classroomWorkspace: ClassroomWorkspaceStore? {
        notebookOpener.notebook?.classroomWorkspace
    }

    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #endif
    /// The key main window's actions, so the Go and Classroom menus act in
    /// that window.
    @FocusedValue(\.quickCapture) private var quickCapture

    var body: some Commands {
        // 1. STANDARD "NEW" ITEMS (File > New)
        // Key-window-targeted via @FocusedValue — see AppCommands.swift.
        FileNewCommands()

        // 2. STANDARD "IMPORT/EXPORT" ITEMS (File > Import)
        // Moves Imports, Backups, and Restores here
        CommandGroup(replacing: .importExport) {
            Section {
                // Backing up and restoring are Settings › Sync and backup's
                // job (its Back Up Now shows how it went); nothing handled the
                // routes these used to post. Not while the notebook couldn't be
                // opened: the error screen has its own way back.
                Button("Back Up…") { openSyncBackupSettings() }
                    .keyboardShortcut("b", modifiers: [.command])
                    .disabled(
                        classroomWorkspace?.isShowingSampleClass != false
                            || DatabaseErrorCoordinator.shared.error != nil
                    )

                Button("Restore Data…") { openSyncBackupSettings() }
                    .keyboardShortcut("b", modifiers: [.command, .shift])
                    .disabled(
                        classroomWorkspace?.isShowingSampleClass != false
                            || DatabaseErrorCoordinator.shared.error != nil
                    )
            }
        }

        // File > Wrap Up: Today's Wrap Up button, from the menu. Its Print…
        // menu has the next day's lesson pages.
        CommandGroup(after: .importExport) {
            Button("Wrap Up") { quickCapture?.wrapUp() }
                .disabled(quickCapture == nil)
            // Today's Done for… (plan "Done for the morning").
            Button("Done for the Morning") { quickCapture?.doneFor(.morning) }
                .keyboardShortcut("m", modifiers: [.command, .control])
                .disabled(quickCapture == nil)
            Button("Done for the Day") { quickCapture?.doneFor(.day) }
                .keyboardShortcut("e", modifiers: [.command, .control])
                .disabled(quickCapture == nil)
        }

        // 3. WINDOW MANAGEMENT & SEARCH
        // NOTE: Close (⌘W) is supplied automatically by SwiftUI for WindowGroup
        // scenes — we no longer hand-roll it via NSApplication.keyWindow.
        // Find (⌘F) is key-window-targeted via @FocusedValue — see AppCommands.swift.
        FindCommands()

        // VIEW MENU — standard Show/Hide Sidebar (⌃⌘S) for the NavigationSplitView
        SidebarCommands()
        QuickCaptureButtonCommands()
        #if os(macOS)
        // View › Lesson Overview By: Area or Great Lesson (the library's Overview map).
        LibraryViewCommands()
        #endif

        // The key main window's own, like the Go menu: a switch that would
        // lose an open sheet or detail window asks first, in that window.
        CommandMenu("Classroom") {
            Button("My Class") { quickCapture?.switchClassroom(to: .myClass) }
                .disabled(quickCapture == nil || classroomWorkspace.map { $0.selection == .myClass } ?? true)

            Button("Sample Class") { quickCapture?.switchClassroom(to: .sampleClass) }
                .disabled(
                    quickCapture == nil
                        || classroomWorkspace.map { $0.selection == .sampleClass || $0.isPreparingSample } ?? true
                )

            Divider()

            // The sidebar's year line, for when the sidebar is hidden. One
            // store for both classes (`ClassroomWorkspaceStore`).
            Menu("School Year") {
                if let store = classroomWorkspace?.primaryDependencies.schoolYearStore {
                    SchoolYearMenuItems(store: store)
                }
            }
            .disabled(classroomWorkspace == nil)
        }

        // 4. GO MENU (Navigation)
        // Dedicated menu for navigating between app sections. The key main
        // window's own, like File › New: the shared router's switch was seen
        // by every window, so with two open a background one could move.
        CommandMenu("Go") {
            // The sidebar exactly: its rows in its order, a divider for each
            // of its gaps (slim sidebar, 2026-12-12), plus Whole class, the
            // page at the top of Students.
            Button("Today") { quickCapture?.go(to: .today) }
                .keyboardShortcut("1", modifiers: .command)
                .disabled(quickCapture == nil)

            Button("Up next") { quickCapture?.go(to: .upNext) }
                .keyboardShortcut("2", modifiers: .command)
                .disabled(quickCapture == nil)

            Button("Work") { quickCapture?.go(to: .work) }
                .keyboardShortcut("3", modifiers: .command)
                .disabled(quickCapture == nil)

            Divider()

            Button("Students") { quickCapture?.go(to: .students) }
                .keyboardShortcut("4", modifiers: .command)
                .disabled(quickCapture == nil)

            Button("Whole class") { quickCapture?.go(to: .wholeClass) }
                .keyboardShortcut("4", modifiers: [.command, .option])
                .disabled(quickCapture == nil)

            Button("Lessons") { quickCapture?.go(to: .lessons) }
                .keyboardShortcut("5", modifiers: .command)
                .disabled(quickCapture == nil)

            Divider()

            // No shortcut of its own: ⌘, is the app menu's Settings…, which
            // opens the Settings window; this opens the sidebar's Settings page.
            Button("Settings") { quickCapture?.go(to: .settings) }
                .disabled(quickCapture == nil)
        }

        // 5. HELP & TROUBLESHOOTING (Help Menu)
        CommandGroup(replacing: .help) {
            #if os(macOS)
            // Opens the window itself, so it works with no main window open
            // (bug hunt 2026-10-17 #36).
            Button("Keyboard Shortcuts") { openKeyboardShortcutsWindow() }
            .keyboardShortcut("/", modifiers: [.command])
            #endif

            // NOTE: A standard "<App> Help" item belongs here once real help
            // content exists (a hosted docs URL or Help Book). The previous
            // item performed no action and bound ⌘? — which macOS reserves for
            // the Help-menu search field — so it was removed rather than ship a no-op.

            // Engineering/diagnostics controls (local-store fallback, in-memory
            // store, iCloud-sync toggle) now live in Settings > Database > Advanced
            // and Data & Sync — not the user-facing Help menu.
            #if DEBUG
            Divider()

            Menu("Troubleshooting (Debug)") {
                Button("Reset Local Database…", role: .destructive) {
                    #if os(macOS)
                    AppBootstrapping.requestResetLocalDatabaseWithConfirmation()
                    #else
                    // Takes effect the next time the app opens.
                    if !AppBootstrapping.armLocalDatabaseResetInDebug() {
                        Self.logger.warning("Local database reset not armed: iCloud sync is off")
                    }
                    #endif
                }
            }
            #endif
        }
    }

    /// Settings › Sync and backup, where restore lives: the Mac's Settings
    /// window, or the Settings page.
    private func openSyncBackupSettings() {
        appRouter.showSyncBackupSettings()
        #if os(macOS)
        openSettings()
        #endif
    }
}
