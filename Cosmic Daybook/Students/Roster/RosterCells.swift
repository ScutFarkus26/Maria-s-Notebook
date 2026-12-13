// RosterCells.swift
// The roster's colors and the warning symbol, shared with the meetings lines
// (the Mac table's cells and the list rows went with the pills page,
// 2026-12-12).

import SwiftUI

/// The roster's colors. Overdue is a darker orange than the system's, so it
/// reads as text on white; every tinted value also has its word or symbol.
enum RosterStyle {
    static let overdue = Color(
        light: Color(red: 0.70, green: 0.32, blue: 0.0),
        dark: Color(red: 1.0, green: 0.62, blue: 0.26)
    )
    static let absent = Color(
        light: Color(red: 0.75, green: 0.13, blue: 0.13),
        dark: Color(red: 1.0, green: 0.45, blue: 0.42)
    )
}

/// The warning symbol beside an overdue value.
struct RosterOverdueMark: View {
    var body: some View {
        Image(systemName: "exclamationmark.triangle.fill")
            .font(AppTheme.ScaledFont.captionSemibold)
            .foregroundStyle(RosterStyle.overdue)
            .accessibilityHidden(true)
    }
}
