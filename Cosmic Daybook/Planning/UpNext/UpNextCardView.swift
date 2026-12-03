//
//  UpNextCardView.swift
//  Cosmic Daybook
//
//  One lesson in Up next: its subject, Target and Big group tags, the lesson,
//  each child with what to check first, any suggestion line, and the three
//  buttons. Also the rest-of-the-week row under the cards.
//

import SwiftUI

struct UpNextCardView: View {
    let card: UpNextTodayModel.Card
    let onGiven: () -> Void
    let onNotReady: () -> Void
    let onNotToday: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                UpNextSubjectChip(subject: card.pick.subject)
                if card.pick.isTarget { UpNextTag(text: "Target") }
                if card.pick.isBigGroup { UpNextTag(text: "Big group") }
                if card.pick.isGiven { UpNextTag(text: "Given") }
            }
            Text(card.lessonName)
                .font(.subheadline.weight(.semibold))
            VStack(alignment: .leading, spacing: 3) {
                let anyToCheck = card.children.contains { $0.checkFirst != nil }
                ForEach(card.children) { child in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(child.name).font(.subheadline)
                        if let check = child.checkFirst ?? (anyToCheck ? "Nothing to check" : nil) {
                            Text(check)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            ForEach(card.pick.notes, id: \.self) { note in
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .italic()
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !card.pick.isGiven {
                HStack(spacing: 8) {
                    Button("Given", action: onGiven)
                        .buttonStyle(.borderedProminent)
                    Button("Not ready…", action: onNotReady)
                        .buttonStyle(.bordered)
                    Button("Not today…", action: onNotToday)
                        .buttonStyle(.bordered)
                }
                .controlSize(.small)
                .disabled(card.planObjectID == nil)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }
}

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
