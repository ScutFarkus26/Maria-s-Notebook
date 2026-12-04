// StudentDetailComponents.swift
// Reusable components extracted from StudentDetailView

import SwiftUI

// MARK: - Departure Banner

/// Banner shown on a former student's profile; covers both withdrawn and transferred.
struct DepartureBanner: View {
    let status: CDStudent.EnrollmentStatus
    let dateDeparted: Date?

    private var title: String {
        status == .transferred ? "Transferred" : "Withdrawn"
    }

    private var icon: String {
        status == .transferred ? "arrow.right.square" : "person.badge.minus"
    }

    private var background: Color {
        status == .transferred ? .indigo : .gray
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
            Text(title)
                .font(AppTheme.ScaledFont.calloutSemibold)
            if let date = dateDeparted {
                Text("on \(DateFormatters.mediumDate.string(from: date))")
                    .font(AppTheme.ScaledFont.callout)
            }
        }
        .foregroundStyle(.white)
        .padding(.vertical, 8)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity)
        .background(background, in: RoundedRectangle(cornerRadius: UIConstants.CornerRadius.medium))
        .padding(.horizontal, AppTheme.Spacing.small)
        .padding(.top, AppTheme.Spacing.small)
    }
}
