// WorksAgendaView+Board.swift
// The Work half's Board (`WorkspaceList.board`): the class's work in four
// columns (`WorkBoardView`) fills the workspace, as the chart does. It reads
// the workspace's own open work, ownership, lesson lookups and enrolled
// roster; only Done this week is fetched by the board itself.

import SwiftUI

extension WorksAgendaView {

    /// True when the Work half is showing its board.
    var showsBoard: Bool { workspaceKind == .work && workspaceList == .board }

    var workBoard: some View {
        WorkBoardView(
            openWork: Array(openWork).uniqueByID,
            ownership: workOwnership,
            roster: rosterStudents,
            lessonsByID: lessonsByID,
            searchText: debouncedSearchText,
            onOpenWork: openDetail
        )
    }
}
