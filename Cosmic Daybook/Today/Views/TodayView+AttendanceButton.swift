// TodayView+AttendanceButton.swift
// The iPad's Attendance button (plan "Today in two halves", step 5): the
// attendance band left the top of Today on iPad, since Nicole takes
// attendance on the Assistant, and a toolbar button with "16 here · 2 absent"
// opens the same attendance grid as a sheet. The iPhone has its own
// Attendance tab, and the Mac keeps its band.

import SwiftUI

extension TodayView {

    /// "Attendance" before anyone is marked, then "16 here · 2 absent".
    static func attendanceButtonTitle(_ summary: AttendanceSummary, taken: Bool) -> String {
        guard taken else { return "Attendance" }
        let here = summary.presentCount + summary.tardyCount
        return summary.absentCount > 0 ? "\(here) here · \(summary.absentCount) absent" : "\(here) here"
    }

    #if os(iOS)
    /// The toolbar button, on the iPad only.
    @ToolbarContentBuilder
    var attendanceToolbarItem: some ToolbarContent {
        if !isIPhoneCompact {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    isAttendanceSheetPresented = true
                } label: {
                    // A toolbar draws a Label as its icon alone, whatever its
                    // style; the count is the point, so the label is one Text.
                    Text("\(Image(systemName: "person.crop.circle.badge.checkmark")) \(attendanceButtonTitle)")
                }
                .accessibilityHint("Opens attendance for the day")
            }
        }
    }

    private var attendanceButtonTitle: String {
        Self.attendanceButtonTitle(viewModel.attendanceSummary, taken: viewModel.attendanceTaken)
    }

    /// The same grid the band opened, in a sheet, with Done.
    var attendanceSheet: some View {
        NavigationStack {
            ScrollView {
                AttendanceExpandedView(
                    date: viewModel.date,
                    isNonSchoolDay: isNonSchoolDaySync(viewModel.date),
                    onChange: { viewModel.reload() },
                    onToast: { message in toast(message) }
                )
                .padding(16)
            }
            .navigationTitle("Attendance")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { isAttendanceSheetPresented = false }
                }
            }
        }
        .presentationDetents([.large])
    }
    #endif
}
