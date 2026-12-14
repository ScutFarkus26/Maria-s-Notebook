// TodayViewNeedsYouSection.swift
// "Needs you": one card at the top of Today with every warning as one row and
// one button (plan "Today in two halves", step 1, `TodayNeedsYou`). It took
// the place of the Up next strip and the "Before you go" line, and hides
// when there is nothing.

import SwiftUI

extension TodayView {

    /// What the card reads, from the view model and Up next.
    var needsYouInput: TodayNeedsYou.Input {
        let model = viewModel.upNext
        let sweep = viewModel.sweep
        let shown = sweep.shown()
        var input = TodayNeedsYou.Input()
        input.unansweredEarlier = min(sweep.earlier, shown)
        input.unansweredToday = max(shown - sweep.earlier, 0)
        guard model.isActive else { return input }
        input.dayCheckLines = model.dayCheckLines
        input.noStrand = UpNextSubject.allCases.compactMap { subject in
            guard let children = model.result?.noStrand[subject], !children.isEmpty else { return nil }
            return TodayNeedsYou.NoStrand(subject: subject.title, children: Set(children))
        }
        input.unplacedLine = model.unplacedLine
        input.waitingOnMac = model.waitingOnMac
        input.message = model.message
        return input
    }

    @ViewBuilder
    var needsYouListSection: some View {
        let model = viewModel.upNext
        let rows = TodayNeedsYou.rows(needsYouInput)
        let flags = model.isActive ? model.flagItems : []
        let notToday = model.isActive ? model.notTodayChildren : []
        if !rows.isEmpty || !flags.isEmpty || !notToday.isEmpty {
            let count = TodayNeedsYou.count(rows: rows, flags: flags.count, notToday: notToday.count)
            let title = count > 0 ? "Needs you · \(count)" : "Needs you"
            #if os(macOS)
            // On the Mac the header is the section's first row, not a
            // Section header: an inset List pins headers, and the Lessons
            // header scrolled underneath this one.
            Section {
                sectionHeader(title)
                    .listRowInsets(EdgeInsets(top: 10, leading: 20, bottom: 2, trailing: 20))
                    .listRowBackground(Color.clear)
                needsYouRows(rows: rows, flags: flags, notToday: notToday)
            }
            #else
            Section {
                needsYouRows(rows: rows, flags: flags, notToday: notToday)
            } header: {
                sectionHeader(title)
            }
            #endif
        }
    }

    @ViewBuilder
    private func needsYouRows(
        rows: [TodayNeedsYou.Row],
        flags: [UpNextFlagItem],
        notToday: [UpNextChild]
    ) -> some View {
        ForEach(rows) { row in
            TodayNeedsYouRow(row: row) { performNeedsYou($0) }
                .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
        }
        ForEach(flags) { item in
            UpNextFlagBanner(model: viewModel.upNext, item: item)
                .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
        }
        if !notToday.isEmpty {
            notTodayRow(notToday)
                .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
        }
    }

    /// "Not today: Maya S, put back · Noa A, put back".
    private func notTodayRow(_ children: [UpNextChild]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Not today")
                .font(AppTheme.ScaledFont.calloutSemibold)
            HStack(spacing: 8) {
                ForEach(children, id: \.id) { child in
                    Button("\(child.name), put back") {
                        viewModel.upNext.backToday(child.id, context: viewContext)
                        viewModel.reload()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityLabel("Put \(child.name) back in today's line")
                }
            }
        }
    }

    func performNeedsYou(_ action: TodayNeedsYou.Action) {
        switch action {
        case .sweep: openSweep()
        case .weekGrid: activeSheet = .upNextGrid
        case .dismissMessage: viewModel.upNext.message = nil
        }
    }
}

/// One row of Needs you: what is wrong, and the one button that fixes it.
struct TodayNeedsYouRow: View {
    let row: TodayNeedsYou.Row
    let perform: (TodayNeedsYou.Action) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                label
                Spacer(minLength: 8)
                button
            }
            VStack(alignment: .leading, spacing: 8) {
                label
                button
            }
        }
        .frame(minHeight: 36)
    }

    private var label: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: row.kind == .warning ? "exclamationmark.circle.fill" : "info.circle")
                .foregroundStyle(row.kind == .warning ? Color.orange : Color.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                    .font(row.kind == .warning ? AppTheme.ScaledFont.calloutSemibold : AppTheme.ScaledFont.callout)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = row.detail {
                    Text(detail)
                        .font(AppTheme.ScaledFont.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var button: some View {
        if let title = row.button, let action = row.action {
            Button(title) { perform(action) }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize()
                .accessibilityLabel("\(title): \(row.title)")
        }
    }
}
