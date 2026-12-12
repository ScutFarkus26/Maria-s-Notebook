// ChildrenWorkItemRow.swift
// One item on the Work page and in the clear-out sheet: its tag, title and
// small line, then Done / Keep practicing / Set aside for practice and
// follow-up work, or its stages and Next stage for longer work.
// Plan: docs/Plans/Plan - Work page.md

import CoreData
import SwiftUI

struct ChildrenWorkItemRow: View {
    let item: ChildrenWorkBoard.Item
    let detail: String
    /// Nil where the row can't open its work (Clear Out): no Open button.
    let onOpen: (() -> Void)?
    let onAction: (ChildrenWorkRules.Action) -> Void
    /// Nil where stages can't be moved (Clear Out): no Next stage button.
    let onNextStage: (() -> Void)?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                summary
                controls
            }
            VStack(alignment: .leading, spacing: 8) {
                summary
                controls
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08)))
    }

    private var summary: some View {
        Button { onOpen?() } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(ChildrenWorkRules.tag(for: item.work.kind))
                    .font(.scaled(.caption, mac: 12, weight: .bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .foregroundStyle(item.work.displayKind.color)
                    .background(item.work.displayKind.color.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.scaled(.subheadline, mac: 14, weight: .semibold))
                        .foregroundStyle(Color.primary)
                        .lineLimit(2)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.scaled(.caption, mac: 12))
                            .foregroundStyle(item.isOld ? Color.orange : Color.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the work")
    }

    private var title: String {
        let trimmed = item.work.title.trimmed()
        return trimmed.isEmpty ? ChildrenWorkRules.tag(for: item.work.kind) : trimmed
    }

    @ViewBuilder
    private var controls: some View {
        if item.group == .longerWork {
            stages
        } else if item.isHersAlone {
            HStack(spacing: 6) {
                Button(ChildrenWorkRules.Action.done.title) { onAction(.done) }
                    .buttonStyle(.borderedProminent)
                Button(ChildrenWorkRules.Action.keepPracticing.title) { onAction(.keepPracticing) }
                    .buttonStyle(.bordered)
                Button(ChildrenWorkRules.Action.setAside.title) { onAction(.setAside) }
                    .buttonStyle(.borderless)
            }
            .controlSize(.large)
            .fixedSize()
        } else if let onOpen {
            Button("Open", action: onOpen)
                .buttonStyle(.bordered)
                .controlSize(.large)
                .help("Shared with other children: open it to finish her part")
        }
    }

    private var stages: some View {
        let titles = ReportStages.titles(of: item.work)
        let current = ReportStages.currentStage(of: item.work) ?? titles.count - 1
        return HStack(spacing: 6) {
            HStack(spacing: 3) {
                ForEach(Array(titles.enumerated()), id: \.offset) { index, name in
                    Text(name)
                        .font(.scaled(.caption2, mac: 12, weight: index == current ? .bold : .regular))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .foregroundStyle(Self.stageText(index, current: current))
                        .background(RoundedRectangle(cornerRadius: 6).fill(Self.stageFill(index, current: current)))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Stage: \(titles[min(current, titles.count - 1)])")
            if let onNextStage {
                Button("Next stage", action: onNextStage)
                    .buttonStyle(.bordered)
                    .controlSize(.large)
            }
        }
        .fixedSize()
    }

    /// The stage she's at in white on the accent, the ones passed in green,
    /// the ones to come in grey.
    private static func stageText(_ index: Int, current: Int) -> Color {
        index == current ? .white : (index < current ? .green : .secondary)
    }

    private static func stageFill(_ index: Int, current: Int) -> Color {
        index == current ? .accentColor : Color.primary.opacity(index < current ? 0 : 0.06)
    }
}

/// The small line under an item's title: the lesson it came from, when it's
/// due (or the book club meets), and who else has it.
enum ChildrenWorkWords {
    static func detail(of item: ChildrenWorkBoard.Item, lessonsByID: [UUID: CDLesson], roster: [CDStudent]) -> String {
        let work = item.work
        var parts: [String] = []
        if let lessonID = UUID(uuidString: work.lessonID), let name = lessonsByID[lessonID]?.name.trimmed(),
           !name.isEmpty {
            parts.append(name)
        }
        if let due = work.dueAt {
            let day = DateFormatters.shortMonthDay.string(from: due)
            parts.append(work.kind == .bookClub ? "meets \(day)" : "due \(day)")
        }
        let others = WorkGrouping.studentIDs(of: work).filter { $0 != item.childID }
        if !others.isEmpty {
            let names = others.compactMap { id in roster.first { $0.id == id }?.shortName }
            if !names.isEmpty {
                parts.append("with \(ListFormatter.localizedString(byJoining: names))")
            }
        }
        if item.isOld, let givenOn = item.givenOn {
            parts.append(ChildrenWorkRules.startedLine(givenOn: givenOn, calendar: AppCalendar.shared))
        }
        return parts.joined(separator: " · ")
    }
}
