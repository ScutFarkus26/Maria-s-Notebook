//
//  UpNextStripParts.swift
//  Cosmic Daybook
//
//  Pieces of Up next drawn on Today: the subject chip and the small tags
//  ("Target", "Lines · 3 of 7") a lesson row wears. The rest of the week is
//  one line under Who's next (`TodayRestOfWeekLine`). The lessons themselves are rows of
//  the Lessons list (plan "One lesson list on Today"); there are no Up next
//  cards since 2026-12-03.
//

import SwiftUI

struct UpNextSubjectChip: View {
    let subject: UpNextSubject

    var body: some View {
        Text(subject.title)
            .font(.scaled(.caption, mac: 12, weight: .semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .foregroundStyle(subject.tint)
            .background(subject.tint.opacity(0.14), in: Capsule())
            .lineLimit(1)
            .fixedSize()
    }
}

struct UpNextTag: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.scaled(.caption2, mac: 12, weight: .semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .overlay(Capsule().stroke(.secondary.opacity(0.5)))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize()
    }
}

extension UpNextSubject {
    var tint: Color {
        switch self {
        case .math: .blue
        case .geometry: .teal
        case .language: .orange
        case .biology: .green
        case .geography: .brown
        case .history: .red
        }
    }
}
