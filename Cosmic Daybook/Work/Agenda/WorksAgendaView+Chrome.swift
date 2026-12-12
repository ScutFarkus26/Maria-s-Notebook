// WorksAgendaView+Chrome.swift
// The workspace's toolbar and iPhone header.
//
// Split from the view for SwiftLint's type-length limit; the state these read
// is declared in WorksAgendaView.swift.

import SwiftUI

extension WorksAgendaView {

    #if os(macOS)
    @ToolbarContentBuilder
    var lessonsAndWorkToolbarContent: some ToolbarContent {
        // A pinned half (the sidebar's Work row) has no other half to pick.
        ToolbarItem(placement: .principal) {
            if pinnedKind == nil {
                Picker("View", selection: workspaceKindBinding) {
                    ForEach(WorkspaceKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 240, idealWidth: 300)
            }
        }

        // The half's live list or its History, beside the half it belongs to.
        // Reports has no History.
        ToolbarItem(placement: .principal) {
            if workspaceKind != .reports {
                workspaceListPicker
            }
        }

        ToolbarItemGroup(placement: .primaryAction) {
            if showsGroupsLink {
                groupsLink
            }

            Button {
                newWorkInThisWindow()
            } label: {
                Label("New Work", systemImage: "plus")
            }

            // No Print or Export PDF on the Work page yet: the menu printed the
            // old grid it replaced, with filters that can no longer be changed.
            // The page's own printout is step 5 of plan "Work page".
        }
    }
    #endif

    var mobileHeader: some View {
        VStack(spacing: 0) {
            ViewHeader(title: screenTitle) {
                HStack(spacing: 12) {
                    if pinnedKind == nil {
                        Menu {
                            ForEach(WorkspaceKind.allCases) { kind in
                                Button {
                                    workspaceKindBinding.wrappedValue = kind
                                } label: {
                                    if kind == workspaceKind {
                                        Label(kind.title, systemImage: "checkmark")
                                    } else {
                                        Label(kind.title, systemImage: kind.systemImage)
                                    }
                                }
                            }
                        } label: {
                            Label(workspaceKind.title, systemImage: workspaceKind.systemImage)
                        }
                    }

                    if showsGroupsLink {
                        groupsLink
                    }

                    Button {
                        newWorkInThisWindow()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("New work")
                    .help("New work")
                }
            }
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(searchPrompt, text: $searchText)
                    .textFieldStyle(.plain)
                    .onSubmit {
                        searchDebounceTask?.cancel()
                        debouncedSearchText = searchText
                    }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color.primary.opacity(UIConstants.OpacityConstants.trace))
            .clipRounded(UIConstants.CornerRadius.control)
            .padding(.horizontal, 16)
            .padding(.bottom, 4)
            // The half's live list or its History. Reports has no History.
            if workspaceKind != .reports {
                workspaceListPicker
                    .padding(.horizontal, 16)
                    .padding(.bottom, 4)
            }
        }
    }

    // MARK: - The pinned calendar pane
    //
    // The calendar sits under whichever list the guide is working from, so
    // scheduling something is a drag downward rather than a trip to another
    // screen. How tall it is lives in `WorksAgendaView+Split.swift`.

    var calendarPane: some View {
        VStack(spacing: 0) {
            calendarPaneHeader
            Divider()
            WeekPlanSection(
                focusedPresentationID: focusedPresentationID,
                onSelectPresentation: openPresentation,
                onOpenWork: openWork(id:)
            )
        }
    }

    /// Folded away, the calendar is only its header. The line above it belongs
    /// to the seam in `WorksAgendaView+Split.swift`; drawing one here as well
    /// is what used to double the rule whenever the calendar was collapsed.
    var collapsedCalendarBar: some View {
        calendarPaneHeader
    }

    var calendarPaneHeader: some View {
        Button {
            adaptiveWithAnimation(.snappy(duration: 0.2)) {
                isCalendarExpanded.toggle()
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isCalendarExpanded ? 90 : 0))
                Label("Scheduled", systemImage: TriageBucket.scheduled.systemImage)
                    .font(.subheadline.weight(.semibold))
                    .labelStyle(.titleAndIcon)
                Spacer()
                if !isCalendarExpanded {
                    Text("Show the week to drag onto it")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isCalendarExpanded ? "Hide the schedule" : "Show the schedule")
    }

    // MARK: - Groups

    /// Groups is a step from the lessons waiting to be given: the Presentations
    /// half's Upcoming list (Ready, Brewing, Follow Up), not its History.
    var showsGroupsLink: Bool {
        workspaceKind == .presentations && !showsHistory
    }

    /// "Groups": the Groups page, where the children ready for the same next
    /// lesson are gathered, in this window.
    var groupsLink: some View {
        Button {
            if let quickCapture {
                quickCapture.go(to: .smallSequencePlanner)
            } else {
                appRouter.navigateTo(.smallSequencePlanner)
            }
        } label: {
            Label("Groups", systemImage: "person.3")
        }
        .help("Open Groups: who is ready for the same next lesson")
    }

    /// New Work opens in this window only: the router's request was obeyed by
    /// every open window (bug hunt 2026-10-11 #5). A window outside RootView
    /// has no per-window actions and falls back to the request.
    func newWorkInThisWindow() {
        if let quickCapture {
            quickCapture.newWork()
        } else {
            appRouter.requestNewWork()
        }
    }
}
