//
//  UpNextStripParts.swift
//  Cosmic Daybook
//
//  Pieces of Up next drawn on Today: the subject chip and the small tags
//  ("Target", "Lines · 3 of 7") a lesson row wears, and the rest-of-the-week
//  row at the foot of the Up next strip. The lessons themselves are rows of
//  the Lessons list (plan "One lesson list on Today"); there are no Up next
//  cards since 2026-12-03.
//

import SwiftUI

struct UpNextSubjectChip: View {
    let subject: UpNextSubject

    var body: some View {
        Text(subject.title)
            .font(.caption.weight(.semibold))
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
            .font(.caption2.weight(.semibold))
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
        }
    }
}

/// "Rest of the week": who is first in line next, and a tile per weekday.
struct UpNextPreviewRow: View {
    let model: UpNextTodayModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.firstInLine.isEmpty ? "Rest of the week" : "Rest of the week · \(model.firstInLine)")
                .font(.caption.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            Text("A preview. It redraws when anything changes, and only today goes on the calendar.")
                .font(.caption2)
                .foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                ForEach(model.preview) { tile in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tile.title).font(.caption.weight(.semibold))
                        Text(tile.detail)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        tile.isSchoolDay ? Color.secondary.opacity(0.08) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8)
                    )
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(.secondary.opacity(0.2)))
                }
            }
        }
    }
}
