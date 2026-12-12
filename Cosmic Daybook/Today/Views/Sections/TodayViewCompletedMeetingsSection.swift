// TodayViewCompletedMeetingsSection.swift
// Completed meetings section for TodayView (left column)

import SwiftUI
import CoreData

extension TodayView {

    // MARK: - Completed Meetings Section

    var completedMeetingsListSection: some View {
        Section {
            if viewModel.completedMeetings.isEmpty {
                emptyStateText("No meetings completed yet")
            } else {
                ForEach(viewModel.completedMeetings) { meeting in
                    let name = completedMeetingStudentName(for: meeting)
                    HStack(spacing: 12) {
                        Image(systemName: "person.crop.circle.badge.checkmark")
                            .font(.scaled(.subheadline, mac: 14))
                            .foregroundStyle(.teal.opacity(0.6))
                            .frame(width: 20)
                        Text(name)
                            .font(AppTheme.ScaledFont.callout)
                            .foregroundStyle(.tertiary)
                        Spacer()
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Completed meeting with \(name)")
                    .id(meeting.id)
                    .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                }
            }
        } header: {
            completedMeetingsSectionHeader
        }
    }

    @ViewBuilder
    var completedMeetingsSectionHeader: some View {
        HStack {
            Text("Completed Meetings")
                .font(AppTheme.ScaledFont.caption)
                .fontWeight(.medium)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .tracking(0.8)
            Spacer()
            let count = viewModel.completedMeetings.count
            if count > 0 {
                Text("\(count)")
                    .font(AppTheme.ScaledFont.captionSmallSemibold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .capsuleFill(Color.teal)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Helpers

    func completedMeetingStudentName(for meeting: CDStudentMeeting) -> String {
        TodayMeetingRows.names(
            for: meeting.studentIDUUID.map { [$0] } ?? [],
            knownStudents: viewModel.meetingStudentsByID
        )
    }
}
