// TodayView+Toolbar.swift
// Today's toolbar on iPhone and iPad. The Mac's is in TodayViewHeader.swift.

import SwiftUI

extension TodayView {

    #if os(iOS)
    /// ‹ Today ›, Go to Date, then +, as on the Mac; the day itself reads in
    /// the title and subtitle (`TodayDayHeading`). The old date field (with ‹ › and a separate Today) ran
    /// the iPhone's bar out of room and folded Today and + into •••.
    @ToolbarContentBuilder
    var toolbarContent: some ToolbarContent {
        // The class control, search and sync dot, on the iPads that draw them
        // in the corner (`todayCornerControls`).
        if let cornerControls {
            TodayCornerToolbarItems(controls: cornerControls)
        }

        attendanceToolbarItem

        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                let prev = previousSchoolDaySync(before: viewModel.date)
                viewModel.date = AppCalendar.startOfDay(prev)
            } label: { Image(systemName: "chevron.left") }
            .accessibilityLabel("Previous School Day")

            todayButton

            Button {
                let next = nextSchoolDaySync(after: viewModel.date)
                viewModel.date = AppCalendar.startOfDay(next)
            } label: { Image(systemName: "chevron.right") }
            .accessibilityLabel("Next School Day")
        }

        ToolbarSpacer(.fixed, placement: .topBarTrailing)

        ToolbarItem(placement: .topBarTrailing) {
            goToDateButton
        }

        ToolbarItem(placement: .topBarTrailing) {
            wrapUpButton
        }

        ToolbarSpacer(.fixed, placement: .topBarTrailing)

        ToolbarItem(placement: .topBarTrailing) {
            toolbarPlusMenu
        }
    }

    #endif
}
