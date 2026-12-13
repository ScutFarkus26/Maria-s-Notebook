// ChildrenWorkView.swift
// The Work page (2026-12-10): the Work half of Lessons & Work. Children down
// the left with their open counts and how many are old; the chosen child's
// open work in two groups, After lessons and Longer work, or "Getting ready"
// (under the lesson each piece leads to, `WorkGettingReadyList`); filter chips; the
// clear-out banner; and "+ New" for a report, project or book club.
// Designed for the iPad mini first; an iPhone gets the children as a menu.
// Rules: `ChildrenWorkRules`. Plan: docs/Plans/Plan - Work page.md

import CoreData
import SwiftUI

struct ChildrenWorkView: View {
    /// Every open work item, from the workspace's own fetch.
    let openWork: [CDWorkModel]
    /// Whose each open row is, built by the workspace with its partition.
    let ownership: WorkOwnership.Reader
    /// The enrolled roster, in the order the rest of the app lists it.
    let roster: [CDStudent]
    let lessonsByID: [UUID: CDLesson]
    let searchText: String
    let onOpenWork: (CDWorkModel) -> Void
    /// A work item a link asked for: the page opens on its child.
    var focusedWorkID: UUID?

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator
    @Environment(\.dependencies) private var dependencies
    #if !os(macOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    @SceneStorage("WorkPage.filter") private var filterRaw: String = ChildrenWorkRules.Filter.all.rawValue
    /// "Getting ready": her work under the lesson it leads to (plan "Giving a lesson", step 6).
    @SceneStorage("WorkPage.byNextLesson") private var byNextLesson = false
    /// The child whose work is showing; nil picks the first with any open.
    @State var selectedChildID: UUID?
    @State private var showsClearOut = false
    @State private var showsNew = false

    private var filter: ChildrenWorkRules.Filter {
        ChildrenWorkRules.Filter(rawValue: filterRaw) ?? .all
    }

    var body: some View {
        let board = ChildrenWorkBoard(
            openWork: openWork, ownership: ownership, roster: roster,
            filter: filter, searchText: searchText, now: Date(), calendar: AppCalendar.shared
        )
        let childID = board.child(selectedChildID)?.id ?? board.children.first(where: { $0.openCount > 0 })?.id
        VStack(spacing: 0) {
            chipsBar
            if !board.oldItems.isEmpty {
                clearOutBanner(board)
            }
            Divider()
            content(board, childID: childID)
        }
        .task(id: focusedWorkID) {
            guard let focusedWorkID,
                  let work = openWork.first(where: { $0.id == focusedWorkID }),
                  let owner = ownership.students(of: work).first ?? WorkGrouping.owner(of: work) else { return }
            selectedChildID = owner
        }
        .sheet(isPresented: $showsClearOut) {
            ChildrenWorkClearOutSheet(board: board, lessonsByID: lessonsByID, onLog: log)
        }
        .sheet(isPresented: $showsNew) {
            NewLongerWorkSheet(roster: roster, preselected: childID)
        }
    }

    // MARK: - Layout

    @ViewBuilder
    private func content(_ board: ChildrenWorkBoard, childID: UUID?) -> some View {
        #if os(macOS)
        sideBySide(board, childID: childID)
        #else
        if horizontalSizeClass == .regular {
            sideBySide(board, childID: childID)
        } else {
            VStack(spacing: 0) {
                childMenu(board, childID: childID)
                Divider()
                childDetail(board, childID: childID)
            }
        }
        #endif
    }

    private func sideBySide(_ board: ChildrenWorkBoard, childID: UUID?) -> some View {
        HStack(spacing: 0) {
            childList(board, childID: childID)
                .frame(width: 240)
            Divider()
            childDetail(board, childID: childID)
        }
    }

    // MARK: - Chips and banner

    private var chipsBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ChildrenWorkRules.Filter.allCases) { chip in
                        Button {
                            filterRaw = chip.rawValue
                        } label: {
                            Text(chip.title)
                                .font(.scaled(.subheadline, mac: 14, weight: .semibold))
                                .padding(.horizontal, 14)
                                .frame(minHeight: 36)
                                .foregroundStyle(chip == filter ? Color.white : Color.primary)
                                .background(
                                    Capsule().fill(chip == filter ? Color.accentColor : Color.primary.opacity(0.06))
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(chip == filter ? .isSelected : [])
                    }
                }
                .padding(.vertical, 8)
            }
            Button {
                showsNew = true
            } label: {
                Label("New", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .help("Start a report, project or book club")
        }
        .padding(.horizontal, 16)
    }

    private func clearOutBanner(_ board: ChildrenWorkBoard) -> some View {
        HStack(spacing: 12) {
            Text(ChildrenWorkRules.bannerText(givenOn: board.oldItems.map(\.givenOn), calendar: AppCalendar.shared))
                .font(.scaled(.subheadline, mac: 14, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Clear out") { showsClearOut = true }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    // MARK: - Her work

    @ViewBuilder
    private func childDetail(_ board: ChildrenWorkBoard, childID: UUID?) -> some View {
        if let childID, let child = board.child(childID) {
            let items = board.items(of: childID)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(child.name).font(.title2.bold())
                        Text(summary(child)).font(.scaled(.subheadline, mac: 14)).foregroundStyle(.secondary)
                    }
                    Picker("Show", selection: $byNextLesson) {
                        Text("By kind").tag(false)
                        Text("Getting ready").tag(true)
                    }
                    // A switch between views: segmented on the Mac, tabs elsewhere
                    // (`ScreenViewPicker`).
                    #if os(macOS)
                    .pickerStyle(.segmented)
                    #else
                    .pickerStyle(.tabs)
                    #endif
                    .labelsHidden()
                    .frame(maxWidth: 320)
                    if byNextLesson {
                        WorkGettingReadyList(
                            items: items, childID: childID, lessons: Array(lessonsByID.values),
                            onOpen: onOpenWork, onDone: { log([$0], .done) }
                        )
                    } else {
                        if items.isEmpty {
                            Text(filter == .all ? "Nothing open." : "Nothing open under \(filter.title).")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(ChildrenWorkRules.Group.allCases) { group in
                            let grouped = items.filter { $0.group == group }
                            if !grouped.isEmpty {
                                section(group, items: grouped)
                            }
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            ContentUnavailableView(
                "No Open Work",
                systemImage: "checkmark.circle",
                description: Text("When a child has work to do, she shows here.")
            )
        }
    }

    private func summary(_ child: ChildrenWorkBoard.Child) -> String {
        var parts = ["\(child.openCount) open"]
        if child.oldCount > 0 { parts.append("\(child.oldCount) from before November") }
        return parts.joined(separator: " · ")
    }

    private func section(_ group: ChildrenWorkRules.Group, items: [ChildrenWorkBoard.Item]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(group.title.uppercased())
                .font(.scaled(.caption, mac: 12, weight: .bold))
                .foregroundStyle(.secondary)
            ForEach(items) { item in
                ChildrenWorkItemRow(
                    item: item,
                    detail: ChildrenWorkWords.detail(of: item, lessonsByID: lessonsByID, roster: roster),
                    onOpen: { onOpenWork(item.work) },
                    onAction: { action in log([item.work], action) },
                    onNextStage: { nextStage(item.work) }
                )
            }
        }
    }

    // MARK: - Writes

    /// Logs one button on some rows in one save, with Undo in the toast.
    private func log(_ rows: [CDWorkModel], _ action: ChildrenWorkRules.Action) {
        let toasts = dependencies.toastService
        let context = viewContext
        let coordinator = saveCoordinator
        do {
            let receipt = try WorkLogService.log(
                rows.map { WorkLogService.Entry(work: $0, status: action.status) },
                context: context, saveCoordinator: coordinator
            )
            toasts.show(action.toast(count: receipt.rows), type: .success, duration: 5, undoAction: {
                do {
                    try WorkLogService.undo(receipt.token, context: context, saveCoordinator: coordinator)
                } catch {
                    toasts.showError("Couldn't undo that. Try again.")
                }
            })
        } catch {
            toasts.showError("Couldn't save that. Try again.")
        }
    }

    private func nextStage(_ work: CDWorkModel) {
        guard let current = ReportStages.currentStage(of: work) else { return }
        let titles = ReportStages.titles(of: work)
        let next = min(current + 1, titles.count - 1)
        guard ReportStages.setStage(next, of: work, context: viewContext, saveCoordinator: saveCoordinator) else {
            dependencies.toastService.showError("Couldn't move it to the next stage. Try again.")
            return
        }
    }
}
