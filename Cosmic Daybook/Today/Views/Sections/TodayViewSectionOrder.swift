// TodayViewSectionOrder.swift
// The order Today's sections appear in, on each platform.
//
// Plan "Today in two halves" (2026-12-10): Needs you, the Jewish school
// add-on's This week card, the lessons in two halves (Morning, Afternoon),
// then "Also today": three lines that open their sections in place (Who's
// next, Meetings and work, Todos and the rest). The iPad draws the same list
// (attendance is a toolbar button there); the iPhone too.
//
// The Mac splits it in two: Needs you and the two halves are the wide left
// column, and a fixed 340-pt right column holds This week and Also today,
// open by default. A todo opens in an inspector at the window's trailing
// edge instead of replacing either column. A lesson's pages or an album
// page open in the same inspector, and while they show the right column
// steps aside so the write-up covers its space
// (`TodayPanel.showsMacRightColumn`); it comes back when they close.
//
// Every section gates itself — see `TodaySectionVisibility` — so this file
// only decides sequence, never whether something shows. The declared
// ordering lives in `TodaySectionVisibility.phoneOrder` /
// `.macLeftColumnOrder` / `.macRightColumnOrder` and `TodayAlsoToday`, which
// the tests pin; the `@ViewBuilder` lists here must match them.

import SwiftUI

extension TodayView {

    var listContent: some View {
        #if os(macOS)
        twoColumnLayout
        #else
        List {
            phoneSections
        }
        .listStyle(.insetGrouped)
        .onScrollPhaseChange { _, _ in noteRecentNotesActivity() }
        .quickCaptureButtonClearance()
        .refreshable {
            viewModel.reload()
        }
        #endif
    }

    #if os(iOS)
    /// Mirrors `TodaySectionVisibility.phoneOrder`: Needs you, This week,
    /// the lessons in two halves, then Also today's three lines.
    /// From 3 PM, Wrap-up takes the place of the lessons and Also today
    /// (`TodayWrapUp`).
    @ViewBuilder
    private var phoneSections: some View {
        notTodayListSection
        wrapUpSwitchSection
        needsYouListSection
        if isWrappingUp {
            wrapUpListSections(includesTodos: true)
        } else {
            thisWeekListSection
            agendaListSection
            upNextTimesSections
            alsoTodayListSections
        }
    }
    #endif

    #if os(macOS)
    /// Width of the Mac's right column. Fixed, so the plan takes whatever the
    /// window gives and the side column reads the same at every size.
    private static let macRightColumnWidth: CGFloat = 340

    private var twoColumnLayout: some View {
        HStack(alignment: .top, spacing: 0) {
            List {
                macLeftColumnSections
            }
            .listStyle(.inset)
            .onScrollPhaseChange { _, _ in noteRecentNotesActivity() }
            .frame(minWidth: 360, maxWidth: .infinity)

            if showsMacRightColumn {
                Divider()

                List {
                    macRightColumnSections
                }
                .listStyle(.inset)
                .onScrollPhaseChange { _, _ in noteRecentNotesActivity() }
                .frame(width: Self.macRightColumnWidth)
            }
        }
    }

    /// The right column hides while the side panel shows a lesson's pages or
    /// an album page, so the write-up takes its space; a todo keeps it.
    private var showsMacRightColumn: Bool {
        TodayPanel.showsMacRightColumn(todoOpen: selectedTodoItem != nil, panel: todayPanel)
    }

    /// Mirrors `TodaySectionVisibility.macLeftColumnOrder`: Needs you and
    /// the lessons, Morning and Afternoon.
    /// In Wrap-up the left column holds the wrap-up page instead of the
    /// lessons; the todos stay in the right column.
    @ViewBuilder
    private var macLeftColumnSections: some View {
        wrapUpSwitchSection
        needsYouListSection
        if isWrappingUp {
            wrapUpListSections(includesTodos: false)
        } else {
            agendaListSection
            upNextTimesSections
        }
    }

    /// Mirrors `TodaySectionVisibility.macRightColumnOrder`: This week, then
    /// Also today, its lines open by default.
    @ViewBuilder
    private var macRightColumnSections: some View {
        thisWeekListSection
        alsoTodayListSections
    }

    /// The todo editor, at the window's trailing edge beside the band and
    /// both columns (beside the left column alone while it shows pages).
    /// Attached to the columns alone, the inspector made the
    /// Mac draw a toolbar-height grey band across the top of both lists,
    /// covering their first rows, even while it was closed.
    /// The same panel shows a lesson's album page or its pages (`todayPanel`)
    /// when no todo is open: one inspector, so they never stack.
    func todoInspector(on content: some View) -> some View {
        content.inspector(isPresented: isTodoInspectorPresented) {
            switch TodayPanel.shown(todoOpen: selectedTodoItem != nil, panel: todayPanel) {
            case .albumPage(let page):
                todayPanelContent(.albumPage(page))
            case .lessonPages(let id):
                todayPanelContent(.lessonPages(presentationID: id))
            case .todo, nil:
                todoInspectorContent
                    .inspectorColumnWidth(min: 280, ideal: 320, max: 400)
            }
        }
    }

    /// Whether the inspector is open: exactly when a todo is selected or the
    /// panel holds an album page or pages. Closing it (Done, or the system's
    /// own close) clears both.
    private var isTodoInspectorPresented: Binding<Bool> {
        Binding(
            get: { selectedTodoItem != nil || todayPanel != nil },
            set: { isPresented in
                if !isPresented {
                    selectedTodoItem = nil
                    todayPanel = nil
                }
            }
        )
    }

    /// The todo editor, in the inspector. It used to take over
    /// the agenda column, so opening a todo hid the day's plan.
    @ViewBuilder
    private var todoInspectorContent: some View {
        if let selectedTodoItem {
            VStack(spacing: 0) {
                HStack {
                    Text("Edit To-do")
                        .font(AppTheme.ScaledFont.body.weight(.semibold))
                    Spacer()
                    Button("Done") {
                        self.selectedTodoItem = nil
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Divider()

                // A fresh form per todo: switching rows saves the old one on
                // its way out (`EditTodoForm` saves on disappear).
                EditTodoForm(todo: selectedTodoItem) { self.selectedTodoItem = nil }
                    .id(selectedTodoItem.objectID)
            }
        }
    }
    #endif
}
