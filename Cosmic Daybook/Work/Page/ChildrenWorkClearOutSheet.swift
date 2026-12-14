// ChildrenWorkClearOutSheet.swift
// Clear out (2026-12-10): the open work given before November, by child,
// each with Done / Keep practicing / Set aside, and "Set all aside" for the
// rest in one log with one Undo. Longer work is listed with Open only: its
// stages are moved on the page.
// Plan: docs/Plans/Plan - Work page.md

import CoreData
import SwiftUI

struct ChildrenWorkClearOutSheet: View {
    let board: ChildrenWorkBoard
    let lessonsByID: [UUID: CDLesson]
    let onLog: ([CDWorkModel], ChildrenWorkRules.Action) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                #if os(macOS)
                // A Mac sheet has no title bar: the title sits at the top of the page.
                Text("Clear Out")
                    .font(.title2.bold())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                #endif
                Group {
                    if board.oldItems.isEmpty {
                        ContentUnavailableView(
                            "All Cleared Out",
                            systemImage: "checkmark.circle",
                            description: Text("Nothing from before November is still open.")
                        )
                    } else {
                        list
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            // The last one logged: nothing is left to clear, so the sheet goes
            // and the page's toast keeps its Undo.
            .onChange(of: board.oldItems.isEmpty) { _, isEmpty in
                if isEmpty { dismiss() }
            }
            .navigationTitle("Clear Out")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !setAsideRows.isEmpty {
                    Button {
                        onLog(setAsideRows, .setAside)
                    } label: {
                        Text("Set all aside (\(setAsideRows.count))")
                            .frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .padding()
                    .background(.bar)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 620, minHeight: 520)
        #endif
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(childGroups, id: \.child.id) { group in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(group.child.name).font(.headline)
                        ForEach(group.items) { old in
                            ChildrenWorkItemRow(
                                item: old.item,
                                detail: ChildrenWorkWords.detail(
                                    of: old.item, lessonsByID: lessonsByID,
                                    roster: dependencies.roster.enrolled
                                ),
                                onOpen: nil,
                                onAction: { action in onLog([old.item.work], action) },
                                onNextStage: nil
                            )
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    /// The old items under each child, in the roster's order.
    private var childGroups: [(child: ChildrenWorkBoard.Child, items: [ChildrenWorkBoard.OldItem])] {
        board.children.compactMap { child in
            let items = board.oldItems.filter { $0.item.childID == child.id }
            return items.isEmpty ? nil : (child, items)
        }
    }

    /// What "Set all aside" logs: every old practice and follow-up row that
    /// is one child's alone. Shared rows and longer work are left for the
    /// guide to open.
    private var setAsideRows: [CDWorkModel] {
        board.oldItems
            .filter { $0.item.group == .afterLessons && $0.item.isHersAlone }
            .map(\.item.work)
    }
}
