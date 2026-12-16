// TodayViewToolbarPlusMenu.swift
// Today's Add menu: Lesson, Meeting, Event, Note, with To-do, Work and
// Practice under More, and Up next's sheets.
// The sheets RootView owns open through this window's `QuickCaptureActions`,
// not the router's shared flags, which every main window obeyed.

import SwiftUI

extension TodayView {

    /// Add: Lesson, Meeting, Event, Note (slim sidebar, 2026-12-12), then
    /// the rest under More. The same menu on the Mac's toolbar and the iPad's
    /// and iPhone's.
    @ViewBuilder
    var toolbarPlusMenu: some View {
        Menu {
            TodayQuickCaptureButton(title: "Lesson", systemImage: "book") {
                $0?.perform(.newPresentation)
            }
            Button {
                activeSheet = .addMeeting(day: viewModel.date)
            } label: {
                Label("Meeting", systemImage: "person.2")
            }
            Button {
                activeSheet = .addEvent(day: viewModel.date)
            } label: {
                Label("Event", systemImage: "star")
            }
            Button {
                activeSheet = .quickNote(studentIDs: nil)
            } label: {
                Label("Note", systemImage: "square.and.pencil")
            }
            Menu("More") {
                Button {
                    activeSheet = .newTodo(defaultDate: todoDay.newTodoDate)
                } label: {
                    Label("To-do", systemImage: PieMenuAction.newTodo.icon)
                }
                TodayQuickCaptureButton(title: "Work", systemImage: PieMenuAction.newWorkItem.icon) {
                    $0?.perform(.newWorkItem)
                }
                TodayQuickCaptureButton(title: "Practice", systemImage: PieMenuAction.recordPractice.icon) {
                    $0?.perform(.recordPractice)
                }
            }
            upNextMenuItems
            #if os(iOS)
            // The Mac has its own toolbar button (`doneForToolbarMenu`).
            if showsDoneFor {
                Divider()
                doneForMenuItems
            }
            #endif
        } label: {
            Label("Add", systemImage: "plus")
        }
        .help("Add a lesson, meeting, event or note")
    }

    /// Up next's Week grid, Plan a lesson and Mark ready (when a subject
    /// waits on Mark ready), on a day Up next runs. They sat on the Up next
    /// strip until it folded into Needs you (plan "Today in two halves").
    @ViewBuilder
    var upNextMenuItems: some View {
        let model = viewModel.upNext
        if model.isActive {
            Divider()
            Button {
                activeSheet = .upNextGrid
            } label: {
                Label("Week Grid…", systemImage: "square.grid.3x3")
            }
            Button {
                activeSheet = .upNextPlanLesson
            } label: {
                Label("Plan a Lesson…", systemImage: "calendar.badge.plus")
            }
            if UpNextSubject.allCases.contains(where: { model.mode($0) == .whenReady }) {
                Button {
                    activeSheet = .upNextMarkReady
                } label: {
                    Label("Mark Ready…", systemImage: "checkmark.seal")
                }
            }
        }
    }
}

/// A `+` menu item that runs in this window: reads the window's
/// `QuickCaptureActions` from the environment (an extension of `TodayView`
/// can't add the property itself).
private struct TodayQuickCaptureButton: View {
    let title: String
    let systemImage: String
    let action: (QuickCaptureActions?) -> Void
    @Environment(\.quickCaptureActions) private var quickCapture

    var body: some View {
        Button {
            action(quickCapture)
        } label: {
            Label(title, systemImage: systemImage)
        }
    }
}
