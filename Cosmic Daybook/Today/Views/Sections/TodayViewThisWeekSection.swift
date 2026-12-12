// TodayViewThisWeekSection.swift
// Today's This week card (plan "Jewish school add-on", step 5): the parsha,
// the chag near, how many of Danny's lessons connect and a Hebrew birthday,
// at the head of the side of Today. Tapping it opens the This week sheet.
// Only with the Jewish school add-on's This week part on.

import SwiftUI

extension TodayView {

    @ViewBuilder
    var thisWeekListSection: some View {
        if judaicAddOn.thisWeek {
            Section {
                ThisWeekCard(date: viewModel.date) {
                    activeSheet = .thisWeek(date: viewModel.date, opensYearMap: false)
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
            }
        }
    }

    /// The retired This Week's Parsha and Parsha Calendar rows land here
    /// (`ScreenLanding.thisWeek`): the sheet opens on its week, or on the
    /// year map. Taken even with the part off, so it doesn't linger.
    func takeThisWeekLanding() {
        #if os(iOS)
        if appRouter.consumeScreenLanding(where: { $0 == .attendanceSheet ? true : nil }) == true {
            isAttendanceSheetPresented = true
            return
        }
        #endif
        let opensYearMap = appRouter.consumeScreenLanding { landing -> Bool? in
            if case .thisWeek(let opensYearMap) = landing { return opensYearMap }
            return nil
        }
        guard let opensYearMap, judaicAddOn.thisWeek else { return }
        activeSheet = .thisWeek(date: viewModel.date, opensYearMap: opensYearMap)
    }
}
