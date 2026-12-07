// WorksAgendaView+Chart.swift
// The Work half's Chart (`WorkspaceList.chart`): the work chart
// (`WorkChartView`) fills the workspace, as History does, since nothing on
// it is dragged onto the calendar. It reads the workspace's own open work,
// lesson lookups and enrolled roster: no fetch of its own.

import SwiftUI

extension WorksAgendaView {

    /// True when the Work half is showing its chart.
    var showsChart: Bool { workspaceKind == .work && workspaceList == .chart }

    var workChart: some View {
        WorkChartView(
            works: Array(openWork).uniqueByID,
            lessonsByID: lessonsByID,
            students: rosterStudents,
            searchText: debouncedSearchText
        )
    }
}
