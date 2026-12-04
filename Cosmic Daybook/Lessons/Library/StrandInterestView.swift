// StrandInterestView.swift
// A cultural album's open strands (plan "Library essentials", Step 6; mockup
// board 4), in the library's middle column: the key stories on top as
// whole-class openers, then a card per strand with who asked for it, who it
// is open to, the next lesson for the group, Plan group and Add a child.
//
// The cards are plain views in a non-lazy grid whose column count follows
// the width, so the column (300–560 pt on the Mac) shows one or two and a
// picture can draw them.

import CoreData
import SwiftUI

struct StrandInterestView: View {
    let board: StrandInterest.Board
    /// The class, for Add a child's picker.
    let students: [CDStudent]
    let onPlan: (StrandInterest.Card) -> Void
    let onAdd: (StrandInterest.Card, Set<UUID>) -> Void
    let onOpenLesson: (String) -> Void

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                StrandInterestBoard(
                    board: board, width: proxy.size.width,
                    card: { card in
                        StrandInterestCardCell(
                            card: card, students: students,
                            onPlan: { onPlan(card) }, onAdd: { onAdd(card, $0) }, onOpenLesson: onOpenLesson
                        )
                    }
                )
            }
        }
    }
}

/// The board itself: title, key stories, strand cards. `card` draws one
/// strand (the screen's cell with its picker, or the plain card).
struct StrandInterestBoard<CardView: View>: View {
    let board: StrandInterest.Board
    let width: CGFloat
    @ViewBuilder let card: (StrandInterest.Card) -> CardView

    private var columns: Int { max(1, Int((width - 28) / 270)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            LibraryListTitle(
                title: "\(board.area) · open strands",
                subtitle: "The key stories stay whole-class openers. After that a strand is open to everyone "
                    + "who has heard its story, and children who ask for it (Mark ready) make a small group."
            )
            if !board.keyStories.isEmpty {
                grid(board.keyStories, columns: max(1, Int((width - 28) / 220))) { StrandKeyStoryCard(story: $0) }
            }
            if board.cards.isEmpty {
                Text("No strands with lessons to give yet.")
                    .font(AppTheme.ScaledFont.callout)
                    .foregroundStyle(.secondary)
            } else {
                grid(board.cards, columns: columns, content: card)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func grid<Item: Identifiable, Content: View>(
        _ items: [Item], columns: Int, @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        let rows = stride(from: 0, to: items.count, by: columns).map {
            Array(items[$0..<min($0 + columns, items.count)])
        }
        return Grid(alignment: .topLeading, horizontalSpacing: 10, verticalSpacing: 10) {
            ForEach(rows.indices, id: \.self) { index in
                GridRow {
                    ForEach(rows[index]) { item in
                        content(item).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    // Keep a short last row's cards the width of the others.
                    ForEach(rows[index].count..<columns, id: \.self) { _ in Color.clear.gridCellUnsizedAxes(.vertical) }
                }
            }
        }
    }
}

/// A whole-class opener.
struct StrandKeyStoryCard: View {
    let story: StrandInterest.KeyStory

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("KEY STORY · WHOLE CLASS")
                .font(AppTheme.ScaledFont.caption)
                .fontWeight(.semibold)
                .foregroundStyle(Color.accentColor)
            Text(story.lesson.name)
                .fontWeight(.semibold)
            Text(story.line)
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor.opacity(0.25)))
        .accessibilityElement(children: .combine)
    }
}

/// One strand's card. Plain, so a picture can draw it; the buttons call
/// back.
struct StrandInterestCard: View {
    let card: StrandInterest.Card
    var onPlan: () -> Void = {}
    var onAdd: () -> Void = {}
    var onOpenLesson: (String) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(card.title)
                    .fontWeight(.semibold)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Text(card.countLine)
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
            if card.askers.isEmpty {
                Text("No asks yet")
                    .font(AppTheme.ScaledFont.callout)
                    .foregroundStyle(.secondary)
            } else {
                Text("\(Text("Asked:").fontWeight(.semibold)) \(card.askers.map(\.name).joined(separator: ", "))")
                    .font(AppTheme.ScaledFont.callout)
            }
            Text(card.statusLine)
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(.secondary)
            if let later = card.laterLine {
                Text(later)
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.secondary)
            }
            if card.stepCount < card.lessonCount {
                Text("Steps that share one file count as one presentation")
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.secondary)
            }
            buttons
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.Colors.paneBackground, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.12)))
    }

    private var buttons: some View {
        HStack(spacing: 6) {
            if let planTitle = card.planTitle {
                Button(planTitle, action: onPlan)
                    .buttonStyle(.borderedProminent)
                    .help("Put them on one plan of \(card.groupLesson?.name ?? "the lesson") and open it")
            }
            if card.addTarget != nil {
                Button("Add a child", action: onAdd)
                    .buttonStyle(.bordered)
                    .help("Mark \(card.addTarget?.name ?? "the next lesson") ready for more children")
            }
            Spacer(minLength: 0)
            if let lesson = card.groupLesson ?? card.firstLesson {
                Button("Open lesson", systemImage: "book") { onOpenLesson(lesson.id) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Open \(lesson.name)")
            }
        }
        .controlSize(.small)
        .padding(.top, 2)
    }
}

/// The screen's card: the plain card with Add a child's picker.
private struct StrandInterestCardCell: View {
    let card: StrandInterest.Card
    let students: [CDStudent]
    let onPlan: () -> Void
    let onAdd: (Set<UUID>) -> Void
    let onOpenLesson: (String) -> Void

    @State private var picking = false
    @State private var picked: Set<UUID> = []
    @Environment(\.managedObjectContext) private var viewContext

    var body: some View {
        StrandInterestCard(
            card: card, onPlan: onPlan,
            onAdd: {
                picked = []
                picking = true
            },
            onOpenLesson: onOpenLesson
        )
        .popover(isPresented: $picking, arrowEdge: .bottom) {
            StudentPickerPopover(
                students: students,
                selectedIDs: $picked,
                onDone: { picking = false },
                allowsCreatingStudents: false,
                lessonOnRecord: card.addTarget.flatMap { UUID(uuidString: $0.id) }
                    .flatMap { viewContext.object(CDLesson.self, id: $0) }
            )
            .padding(12)
            .frame(minWidth: 320)
        }
        .onChange(of: picking) { _, open in
            if !open, !picked.isEmpty { onAdd(picked) }
        }
    }
}
