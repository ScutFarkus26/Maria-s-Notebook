// LessonReadyCheckSection.swift
// The top of the lesson page (plan "Giving a lesson", step 3, mockups M1 and
// M2): "Who's in it, and are they ready?". One row per child (Got it / Shaky
// / didn't have it on the lesson before, her practice and follow-up on the
// strand, and Ready / Almost / Not yet); 9 or more children fold the ready
// ones into one line with Show all. Below them, "2 of 4 ready" and why,
// one sentence per reason with the children named together. Where the
// sheet lets the group change (Danny, 2026-12-16), each row has a remove
// control and "Add Children…" ends the list, as his old presentation screen
// had. Start, Finish and Later live on the sheet's bar, not here. The rules
// are `LessonReadyCheck`; the roster changes `LessonFlowRoster`.

import SwiftUI

struct LessonReadyCheckSection: View {
    let check: LessonReadyCheck
    /// Takes a child off the lesson; nil where the group can't change here.
    var onRemove: ((ReadyCheckChild) -> Void)?
    /// Opens the list of children to add; nil where the group can't change here.
    var onAddChildren: (() -> Void)?

    @State private var showsAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Who's in it, and are they ready?")
                .font(AppTheme.ScaledFont.bodySemibold)
            if check.folds && !showsAll {
                foldedLine
                ForEach(check.exceptions) { childRow($0) }
            } else {
                ForEach(check.children) { childRow($0) }
            }
            if let onAddChildren {
                Button(action: onAddChildren) {
                    Label("Add Children…", systemImage: "person.badge.plus")
                        .frame(minHeight: 32)
                }
                .buttonStyle(.borderless)
                .frame(minHeight: 44)
                .help("Adds children to this lesson")
            }
            summary
        }
        .padding(16)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Rows

    /// "7 of 9 are ready" with their names and Show all.
    private var foldedLine: some View {
        let ready = check.children.filter { $0.readiness(exempt: check.exempt) == .ready }
        return VStack(alignment: .leading, spacing: 4) {
            Label("\(ready.count) of \(check.children.count) are ready", systemImage: "checkmark.circle.fill")
                .font(AppTheme.ScaledFont.calloutSemibold)
                .foregroundStyle(.green)
            Text(ready.map(\.name).joined(separator: ", "))
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(.secondary)
            Button("Show all \(check.children.count)") { showsAll = true }
                .buttonStyle(.borderless)
                .frame(minHeight: 44)
        }
    }

    private func childRow(_ child: ReadyCheckChild) -> some View {
        let readiness = child.readiness(exempt: check.exempt)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(child.name).font(AppTheme.ScaledFont.calloutSemibold)
                Spacer(minLength: 8)
                Text(readiness.title)
                    .font(AppTheme.ScaledFont.captionSemibold)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .foregroundStyle(color(readiness))
                    .background(color(readiness).opacity(0.15), in: Capsule())
                    .accessibilityLabel(readiness.title)
                removeButton(child)
            }
            if let previous = child.previousLesson, !check.everyoneMissedPrevious {
                if let day = child.previousGivenOn {
                    fact(
                        child.shaky ? "Shaky" : "Got it",
                        detail: "\(previous), \(Self.day(day))",
                        warns: child.shaky && !check.exempt
                    )
                } else {
                    fact("Didn't have it", detail: "\(previous) (the lesson before)", warns: !check.exempt)
                }
            }
            ForEach(child.work) { work in
                if work.isOpen {
                    fact(
                        "\(work.kindTitle) open",
                        detail: work.title + (work.isNeededFirst ? " · needed first" : " · not needed first"),
                        warns: !check.exempt
                    )
                } else {
                    fact("\(work.kindTitle) done", detail: work.doneOn.map(Self.day) ?? work.title, warns: false)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .contextMenu {
            if let onRemove, check.children.count > 1 {
                Button("Remove from This Lesson", systemImage: "person.badge.minus", role: .destructive) {
                    onRemove(child)
                }
            }
        }
    }

    /// Takes her off this lesson; not offered for the only child on it.
    @ViewBuilder
    private func removeButton(_ child: ReadyCheckChild) -> some View {
        if let onRemove, check.children.count > 1 {
            Button(role: .destructive) {
                onRemove(child)
            } label: {
                Image(systemName: "minus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Remove \(child.name) from this lesson")
            .help("Takes her off this lesson; she stays in Up next for it, with no day")
        }
    }

    private func fact(_ title: String, detail: String, warns: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: warns ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(warns ? .orange : .green)
                .accessibilityHidden(true)
            Text(title).font(AppTheme.ScaledFont.captionSemibold)
            Text(detail)
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }

    private func color(_ readiness: LessonReadiness) -> Color {
        switch readiness {
        case .ready: .green
        case .almost: .orange
        case .notYet: .red
        }
    }

    private static func day(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day())
    }

    // MARK: - Summary

    private var summary: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            Text(check.summary).font(AppTheme.ScaledFont.bodySemibold)
            if !check.reasons.isEmpty {
                Text(check.reasons)
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
