// TodayViewAlsoTodaySection.swift
// "Also today" (plan "Today in two halves", step 4): everything after the
// lessons, folded into three lines that open in place (`TodayAlsoToday`):
// Who's next, Meetings and work, Todos and the rest. Each line shows its
// count and hides when it has nothing; an open line draws its sections
// right under it. Open lines are remembered on the device; on the Mac they
// start open.
//
// Next up and Up next's rest of the week (one line that opens the Week grid)
// live here too, under Who's next.

import SwiftUI

extension TodayView {

    // MARK: - The lines and what they open

    /// The three lines, each followed by its sections when open. Shared by the
    /// phone list and the Mac's right column.
    @ViewBuilder
    var alsoTodayListSections: some View {
        let first = TodayAlsoToday.allCases.first { alsoTodaySummary($0) != .hidden }
        ForEach(TodayAlsoToday.allCases, id: \.self) { line in
            if case .shown(let count) = alsoTodaySummary(line) {
                alsoTodayLine(line, count: count, isFirst: line == first)
                if isAlsoTodayOpen(line) {
                    alsoTodayContent(line)
                }
            }
        }
    }

    @ViewBuilder
    private func alsoTodayContent(_ line: TodayAlsoToday) -> some View {
        switch line {
        case .whosNext:
            nextUpListSection
            restOfWeekListSection
            readyForNextListSection
            followingPresentationsListSection
        case .meetingsAndWork:
            meetingsListSection
            goneQuietListSection
            scheduleListSection
        case .todosAndRest:
            todosListSection
            dayCardsListSection
            watchingListSection
            recentNotesListSection
            calendarEventsListSection
            doneTodayListSection
        }
    }

    /// One line: "Who's next · 7", what it holds, and a chevron that turns
    /// when it opens.
    private func alsoTodayLine(_ line: TodayAlsoToday, count: Int?, isFirst: Bool) -> some View {
        let isOpen = isAlsoTodayOpen(line)
        return Section {
            Button {
                adaptiveWithAnimation(.snappy(duration: 0.2)) { toggleAlsoToday(line) }
            } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(line.title)
                                .font(AppTheme.ScaledFont.calloutSemibold)
                            if let count {
                                Text("\(count)")
                                    .font(AppTheme.ScaledFont.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Text(line.subtitle)
                            .font(AppTheme.ScaledFont.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.forward")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(count.map { "\(line.title), \($0)" } ?? line.title)
            .accessibilityValue(isOpen ? "Open" : "Closed")
            .accessibilityHint(isOpen ? "Closes this part of Today" : "Opens this part of Today")
            .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
        } header: {
            if isFirst { sectionHeader("Also today") }
        }
    }

    // MARK: - Counts

    /// The line's count and whether it shows (`TodayAlsoToday.summary`).
    func alsoTodaySummary(_ line: TodayAlsoToday) -> TodayAlsoToday.Summary {
        TodayAlsoToday.summary(counts: alsoTodayCounts(line))
    }

    /// How many rows each of the line's sections holds, in its order; nil
    /// for a section that fetches its own (following, todos, watching). The
    /// rest of the week is a look at the week, not something to do: 0.
    private func alsoTodayCounts(_ line: TodayAlsoToday) -> [Int?] {
        switch line {
        case .whosNext:
            return [viewModel.nextUpRows.count, 0, viewModel.readyQueue.snapshot?.items.count ?? 0, nil]
        case .meetingsAndWork:
            let schedule = isNonSchoolDaySync(viewModel.date) ? 0 : viewModel.scheduleRows.count
            return [
                viewModel.meetingsDue.count,
                viewModel.goneQuietItems.count,
                schedule
            ]
        case .todosAndRest:
            return [
                nil, activeDayCards.count, nil, viewModel.recentNotes.count,
                viewModel.todaysCalendarEvents.count, doneTodayTotalCount
            ]
        }
    }

    // MARK: - Open and closed

    func isAlsoTodayOpen(_ line: TodayAlsoToday) -> Bool {
        TodayAlsoToday.openLines(from: alsoTodayOpenStored).contains(line)
    }

    private func toggleAlsoToday(_ line: TodayAlsoToday) {
        var open = TodayAlsoToday.openLines(from: alsoTodayOpenStored)
        if open.remove(line) == nil { open.insert(line) }
        alsoTodayOpenStored = TodayAlsoToday.storing(open)
    }

    // MARK: - Who's next's own sections

    /// Next up: every undated plan, longest wait first, with Add to Today.
    @ViewBuilder
    var nextUpListSection: some View {
        if !viewModel.nextUpRows.isEmpty {
            Section {
                TodayNextUpList(rows: viewModel.nextUpRows) { addNextUpToToday($0) }
                    .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
            }
        }
    }

    /// Up next's rest of the week: who is first in line, a tile per day.
    @ViewBuilder
    var restOfWeekListSection: some View {
        if viewModel.upNext.isActive {
            // One line, no header (Danny, 2026-12-10): the days come from the
            // Week grid, which the line opens.
            Section {
                TodayRestOfWeekLine(
                    days: TodayRestOfWeek.line(viewModel.upNext.preview),
                    firstInLine: viewModel.upNext.firstInLine
                ) { activeSheet = .upNextGrid }
                .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
            }
        }
    }
}
