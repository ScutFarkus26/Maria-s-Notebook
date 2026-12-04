import SwiftUI

extension AssistantAttendanceView {

    /// A day with no school, in the grid's place, with "School Is in Session
    /// Today" where she may say so (`AssistantSchoolInSession`): today, on a
    /// phone that may mark, a day not locked, and never in the Sample Class.
    func dayOffView(
        _ dayOff: AssistantAttendanceViewModel.DayOff, viewModel: AssistantAttendanceViewModel
    ) -> some View {
        let offers = AssistantSchoolInSession.offers(
            isToday: viewModel.isToday, mayWrite: viewModel.roleMayWrite, isLocked: viewModel.isLocked
        ) && !AssistantSampleClass.isActive
        return AssistantDayOffView(
            dayOff: dayOff, isToday: viewModel.isToday, onCheckAgain: { viewModel.load() },
            onSchoolInSession: offers ? { viewModel.confirmSchoolInSession() } : nil
        )
        .background { AssistantBackdrop(isToday: viewModel.isToday, isLate: false, date: viewModel.date) }
    }
}
