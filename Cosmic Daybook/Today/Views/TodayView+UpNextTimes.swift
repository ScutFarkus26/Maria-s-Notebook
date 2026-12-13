// TodayView+UpNextTimes.swift
// Up next's running list on Today (plan "Up next running list", step 7):
// the times and "If there's time" after the lessons while teaching
// (`UpNextTodaySections`). In Wrap-up, "Ready for <day>" shows the next
// day's times (`ReadyForTomorrowSections`).

import SwiftUI

extension TodayView {

    @ViewBuilder
    var upNextTimesSections: some View {
        if viewModel.upNext.isActive, AppCalendar.shared.isDateInToday(viewModel.date) {
            UpNextTodaySections(model: viewModel.upNext, reloadToken: upNextTimesToken)
        }
    }

    /// Moves with every reload that could move a time: a lesson given or
    /// planned, Up next's picks, the clock.
    private var upNextTimesToken: Int {
        var hasher = Hasher()
        hasher.combine(viewModel.upNext.cards.map(\.id))
        hasher.combine(viewModel.todaysLessons.count(where: \.isPresented))
        hasher.combine(viewModel.agendaItems.count)
        hasher.combine(wrapUpClock)
        return hasher.finalize()
    }
}
