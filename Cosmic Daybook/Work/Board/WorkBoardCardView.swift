// WorkBoardCardView.swift
// One card on Work › Board: the circle (Done, the Work page's Done button;
// on a card already done, back to Working on it), the title, the children,
// its kind, a count of parts, stages or steps, and its date, orange when
// it's late. Tap the card to open the work; its menu moves it to another
// column.

import SwiftUI

struct WorkBoardCardView: View {
    let card: WorkBoard.Card
    let onOpen: () -> Void
    let onMove: (WorkBoardRules.Column) -> Void

    private var isDone: Bool { card.column == .doneThisWeek }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            tick
            Button(action: onOpen) {
                summary
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the work")
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 8)
        .background(Garden.card, in: RoundedRectangle(cornerRadius: 12))
        .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
        .opacity(isDone ? 0.65 : 1)
        .contextMenu { menu }
    }

    private var tick: some View {
        Button {
            onMove(isDone ? .workingOnIt : .doneThisWeek)
        } label: {
            Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(isDone ? Color.green : Color.secondary)
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isDone ? "Move back to Working on it" : "Mark done")
        .accessibilityValue(card.title)
        .help(isDone ? "Move back to Working on it" : "Mark done")
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(card.title)
                .font(.scaled(.subheadline, mac: 13, weight: .bold))
                .foregroundStyle(Color.primary)
                .strikethrough(isDone)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            if !card.children.isEmpty {
                Text(card.children)
                    .font(.scaled(.caption, mac: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            // One line when it fits, else the date drops under the chip.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    kindChip
                    countLabel
                    dateText
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        kindChip
                        countLabel
                    }
                    dateText
                }
            }
        }
    }

    private var kindChip: some View {
        Text(ChildrenWorkRules.tag(for: card.kind))
            .font(.scaled(.caption2, mac: 10.5, weight: .heavy))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .foregroundStyle(card.kind.color)
            .background(card.kind.color.opacity(0.15), in: Capsule())
    }

    @ViewBuilder
    private var countLabel: some View {
        if let count = card.count {
            Label(count, systemImage: "list.bullet")
                .font(.scaled(.caption2, mac: 11, weight: .heavy))
                .foregroundStyle(.secondary)
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
                .fixedSize()
        }
    }

    @ViewBuilder
    private var dateText: some View {
        if let line = card.dateLine {
            Text(line.text)
                .font(.scaled(.caption2, mac: 11, weight: .heavy))
                .foregroundStyle(Self.color(line.tone))
                .lineLimit(1)
                .fixedSize()
        }
    }

    @ViewBuilder
    private var menu: some View {
        Button("Open", systemImage: "arrow.up.forward.square", action: onOpen)
        Divider()
        ForEach(WorkBoardRules.moves(from: card.column)) { column in
            Button(column.title) { onMove(column) }
        }
    }

    private static func color(_ tone: WorkBoardRules.Tone) -> Color {
        switch tone {
        case .plain: .secondary
        case .late: .orange
        case .done: .green
        }
    }
}
