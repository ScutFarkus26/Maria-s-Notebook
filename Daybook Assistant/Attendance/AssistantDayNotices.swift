import SwiftUI

/// A locked day, a failed save, or a day off she said is a school day, above
/// the attendance grid; nothing otherwise. Each line sits in the same
/// frosted capsule as the count line (`AssistantGridLabelStyle`), so it
/// stays readable on a picture background; on Sky and Plain it's plain, as
/// the count is (Assistant audit 2026-12-04, item 6).
struct AssistantDayNotices: View {
    let viewModel: AssistantAttendanceViewModel
    @Environment(\.horizontalSizeClass) private var sizeClass

    static func shows(for viewModel: AssistantAttendanceViewModel) -> Bool {
        viewModel.isLocked || viewModel.errorMessage != nil || viewModel.schoolConfirmedHere
    }

    /// The line under a day off she said is a school day.
    static let schoolInSessionLine = "School is in session today on this iPhone."

    var body: some View {
        if Self.shows(for: viewModel) {
            VStack(alignment: .leading, spacing: 6) {
                if viewModel.isLocked {
                    notice(Label("Your guide has locked this day.", systemImage: "lock.fill"), isError: false)
                }
                if viewModel.schoolConfirmedHere {
                    notice(Label(Self.schoolInSessionLine, systemImage: "calendar.badge.checkmark"), isError: false)
                }
                if let error = viewModel.errorMessage {
                    notice(Label(error, systemImage: "exclamationmark.triangle.fill"), isError: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func notice(_ label: some View, isError: Bool) -> some View {
        label
            .font(.footnote.weight(.medium))
            .foregroundStyle(isError ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 5)
            .modifier(AssistantGridLabelStyle(isCompact: sizeClass == .compact))
    }
}
