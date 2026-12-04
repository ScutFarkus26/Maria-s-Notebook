//  AppCommands.swift
//  Cosmic Daybook
//
//  Menu-bar commands that must act on the KEY window's content.
//
//  These use @FocusedValue instead of NotificationCenter posts or shared-router
//  Bool flags so that a command targets exactly one window — the key one — and
//  is disabled when no main window is frontmost (e.g. only a detail window is
//  open, or all windows are closed). This avoids three failure modes of the
//  broadcast approach: the same sheet opening in every main window at once,
//  commands firing into a background window while a detail window is key, and
//  one-shot trigger flags being stranded `true` with no observer alive.

import SwiftUI

/// Quick-capture actions the key main window exposes to the menu bar.
/// Mirrors `PieMenuAction` so File > New and the radial quick-command menu
/// always offer the same set.
///
/// A reference type, like `FocusedSearchAction` below: RootView creates one
/// per window and fills in its handlers, so the focused value keeps its
/// identity across RootView's body passes and File > New is not rebuilt on
/// each of them. The command still acts only on the key main window.
final class QuickCaptureActions {
    struct Handlers {
        let newPresentation: () -> Void
        let newWork: () -> Void
        let recordPractice: () -> Void
        let newTodo: () -> Void
        let newNote: () -> Void
        /// The command bar; Today's `+` menu offers it beside the five.
        var openCommandBar: () -> Void = {}
        /// File › New Lesson… / New Student… / Import Students… and the
        /// sidebar's menus: this window goes to Lessons or Students and opens
        /// the sheet there, never another window (`WindowCreateRequests`).
        var newLesson: () -> Void = {}
        var newStudent: () -> Void = {}
        var importStudents: () -> Void = {}
        /// File > Print Tomorrow's Pages, from this window's notebook.
        var printTomorrowsPages: () -> Void = {}
        /// The Go menu: this window switches section, never another window
        /// (`WindowSectionRequests`). Lessons & Work takes the lens to open on.
        var goTo: (RootView.NavigationItem) -> Void = { _ in }
        var openLessonsAndWork: (AppRouter.LessonsAndWorkRequest) -> Void = { _ in }
        /// The Classroom menu: switches, asking in this window first while a
        /// sheet or detail window is open (`RootView.requestClassroomSwitch`).
        var switchClassroom: (ClassroomWorkspace) -> Void = { _ in }
        /// A Handoff this window took (`WindowHandoff`): opens it in this
        /// window, never another one.
        var continueHandoff: (Handoff.Destination) -> Void = { _ in }
        /// A `cosmicdaybook://` link this window took (`WindowHandoff`):
        /// looked up in this window's notebook and opened here.
        var openLink: (NotebookLink.Target) -> Void = { _ in }
    }

    private var handlers: Handlers?

    func setHandlers(_ handlers: Handlers) {
        self.handlers = handlers
    }

    func newPresentation() { handlers?.newPresentation() }
    func newWork() { handlers?.newWork() }
    func recordPractice() { handlers?.recordPractice() }
    func newTodo() { handlers?.newTodo() }
    func newNote() { handlers?.newNote() }
    func openCommandBar() { handlers?.openCommandBar() }
    func newLesson() { handlers?.newLesson() }
    func newStudent() { handlers?.newStudent() }
    func importStudents() { handlers?.importStudents() }
    func printTomorrowsPages() { handlers?.printTomorrowsPages() }
    func go(to item: RootView.NavigationItem) { handlers?.goTo(item) }
    func openLessonsAndWork(_ request: AppRouter.LessonsAndWorkRequest) {
        handlers?.openLessonsAndWork(request)
    }
    func switchClassroom(to workspace: ClassroomWorkspace) { handlers?.switchClassroom(workspace) }
    func continueHandoff(to destination: Handoff.Destination) { handlers?.continueHandoff(destination) }
    func openLink(_ target: NotebookLink.Target) { handlers?.openLink(target) }

    /// Runs one of the radial menu's five actions in this window.
    func perform(_ action: PieMenuAction) {
        switch action {
        case .newPresentation: newPresentation()
        case .newWorkItem: newWork()
        case .recordPractice: recordPractice()
        case .newTodo: newTodo()
        case .newNote: newNote()
        }
    }
}

extension EnvironmentValues {
    /// The enclosing main window's quick-capture actions, for screens inside
    /// it. Nil outside a main window (a detail window, a preview).
    @Entry var quickCaptureActions: QuickCaptureActions?
}

/// A stable, per-window target for the standard Find command.
///
/// Keeping the callback inside this reference type lets the focused-value
/// system compare the target by identity. The command still acts only on the
/// key main window, just as it did when the callback was stored directly.
final class FocusedSearchAction {
    private var action: (() -> Void)?

    func setAction(_ action: @escaping () -> Void) {
        self.action = action
    }

    func clearAction() {
        action = nil
    }

    func invoke() {
        action?()
    }
}

extension FocusedValues {
    /// Provided by the key main window's RootView; nil when no main window is key.
    @Entry var quickCapture: QuickCaptureActions?
    /// Opens the app-wide search UI in the key main window.
    @Entry var openSearch: FocusedSearchAction?
}

/// File > New — standard creation commands plus the quick-capture actions.
struct FileNewCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @FocusedValue(\.quickCapture) private var quickCapture

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            #if os(macOS)
            // Direct openWindow (not a notification) so this works even when
            // zero windows are open and never spawns more than one window.
            Button("New Window") { openWindow(id: "mainWindow") }
                .keyboardShortcut("n", modifiers: [.command, .control])
            Divider()
            #endif

            // Ellipsis per HIG: each of these opens a sheet needing further input.
            // The key window's own, like the quick-capture items below: the
            // shared router's request was answered by whichever window's
            // Lessons or Students saw it first, often one behind the key one.
            Button("New Lesson…") { quickCapture?.newLesson() }
                .keyboardShortcut("n", modifiers: [.command])
                .disabled(quickCapture == nil)

            Button("New Student…") { quickCapture?.newStudent() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(quickCapture == nil)

            Divider()

            // Quick-capture — the floating button's five create actions, in its
            // radial menu's order. Disabled when no main window is key (the
            // closures live on RootView), so each acts on exactly one window.
            Button("New Presentation…") { quickCapture?.newPresentation() }
                .keyboardShortcut("p", modifiers: [.command, .control])
                .disabled(quickCapture == nil)

            // Went through AppRouter's shared trigger, which every main window
            // observes; now it targets the key window like the other four.
            Button("New Work…") { quickCapture?.newWork() }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(quickCapture == nil)

            Button("Record Practice…") { quickCapture?.recordPractice() }
                .keyboardShortcut("r", modifiers: [.command, .control])
                .disabled(quickCapture == nil)

            Button("New Todo…") { quickCapture?.newTodo() }
                .keyboardShortcut("t", modifiers: [.command, .control])
                .disabled(quickCapture == nil)

            Button("New Note…") { quickCapture?.newNote() }
                .keyboardShortcut("k", modifiers: [.command, .control])
                .disabled(quickCapture == nil)
        }
    }
}

/// Edit-menu Find… routed to the key main window's global search.
struct FindCommands: Commands {
    @FocusedValue(\.openSearch) private var openSearch

    var body: some Commands {
        CommandGroup(after: .textEditing) {
            #if os(macOS)
            Button("Find…") { openSearch?.invoke() }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(openSearch == nil)
            #endif
        }
    }
}

/// A Mac-standard View menu toggle for the floating quick-capture button.
struct QuickCaptureButtonCommands: Commands {
    @AppStorage(UserDefaultsKeys.quickCaptureButtonVisible)
    private var isVisible = true

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Toggle("Show Quick Capture Button", isOn: $isVisible)
        }
    }
}
