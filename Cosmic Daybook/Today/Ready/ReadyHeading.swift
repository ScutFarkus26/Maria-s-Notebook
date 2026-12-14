// ReadyHeading.swift
// The small upper-case heading of the wrap-up's sections and "Ready for
// <day>" (plan "Ready for tomorrow").

import SwiftUI

/// The small upper-case heading the wrap-up's sections use.
struct ReadyHeading: View {
    let title: String

    var body: some View {
        Text(title)
            .font(AppTheme.ScaledFont.caption)
            .fontWeight(.medium)
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .tracking(0.8)
    }
}
