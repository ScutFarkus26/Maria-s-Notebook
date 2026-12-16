// TodayViewNextCard.swift
// The Next card: the first lesson on the plan not yet given, drawn open and
// highlighted in place with its Given button (⌘↩, plan "One lesson list on
// Today"; tapping the row opens the lesson). With no lesson pending it
// falls back to the first due check-in, which lives in the todo list rather
// than on the plan, so that one is drawn as a card of its own at the top of
// the Lessons section.

import SwiftUI

extension TodayView {

    // MARK: - Next agenda item

    /// The first row on the plan still to do: a lesson not yet given whose
    /// time hasn't passed (`isTimePassed`), or a booked meeting (they share the running order, `TodayRunningOrder`).
    /// With none, the first due check-in stands in — due check-ins moved off
    /// the agenda into the todo list, and the old Right Now hero kept
    /// proposing one after the move.
    var nextAgendaItem: AgendaItem? {
        let lesson = viewModel.agendaItems.first { item in
            switch item {
            // A lesson whose time has gone by isn't next (Danny's Today at
            // 1:21 PM, 2026-12-16: the morning's lesson with the adolescents
            // was still the open card); the first one still ahead is.
            case .lesson(let sl): return !sl.isPresented && !isTimePassed(sl)
            case .meeting(let meeting): return !isPassedOrUnplaced(meeting)
            default: return false
            }
        }
        return lesson ?? viewModel.followUpCheckIns.first.map {
            .scheduledWork(ScheduledWorkItem(work: $0.work, checkIn: $0.checkIn))
        }
    }

    /// ⌘↩ belongs to the attendance grid's Close Arrival while the grid is
    /// open; the Next card takes it back when the grid closes.
    var nextCardShortcut: KeyboardShortcut? {
        isAttendanceExpanded ? nil : KeyboardShortcut(.return, modifiers: .command)
    }

    func startNextAgendaItem(_ item: AgendaItem) {
        switch item {
        case .lesson(let sl):
            selectedLessonAssignment = sl
        case .meeting(let meeting):
            // A group booking asks who first; its row's Start does that.
            let children = meetingChildren(for: meeting)
            if children.count == 1, let only = children.first { startMeeting(meeting, with: only.id) }
        case .metMeeting:
            break
        case .scheduledWork(let item):
            selectedWorkID = item.work.id
        case .followUp(let item):
            selectedWorkID = item.work.id
        case .groupedFollowUp(let items):
            if let id = items.first?.work.id { selectedWorkID = id }
        }
    }

    // MARK: - Check-in fallback card

    /// The fallback Next card for a due check-in, which is not a row on the
    /// plan.
    @ViewBuilder
    var nextCheckInCard: some View {
        if let next = nextAgendaItem, case .scheduledWork = next,
           let checkIn = viewModel.followUpCheckIns.first {
            HStack(spacing: 10) {
                Image(systemName: nextUpIcon(for: next))
                    .font(.scaled(.caption, mac: 12))
                    .foregroundStyle(nextUpColor(for: next))
                    .frame(width: 20)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Next")
                        .font(AppTheme.ScaledFont.captionSmallSemibold)
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                        .tracking(0.5)
                    Text(nextCheckInDescription(for: checkIn))
                        .font(AppTheme.ScaledFont.calloutSemibold)
                        .lineLimit(2)
                }
                Spacer()
                TodayNextButton(title: "Open", shortcut: nextCardShortcut) {
                    startNextAgendaItem(next)
                }
            }
            .todayNextHighlight(true)
            .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
        }
    }

    // MARK: - Describing an item

    /// The check-in card's line, named as the todo list's row names it
    /// (`followUpStudentNames`): everyone on the work, a former student by
    /// first name. The roster cache holds only enrolled children, so the work
    /// owner's name alone read "Student" for a former student, whose
    /// check-ins are kept on purpose and are often the oldest.
    func nextCheckInDescription(for item: WorkCheckInFollowUp) -> String {
        let lesson = resolveLessonName(for: item.work)
        let names = followUpStudentNames(for: item).map(\.name)
        if names.isEmpty { return "Check \(lesson)" }
        return "Check \(lesson) — \(PresentationSessionSummary.list(names))"
    }

    func nextUpIcon(for item: AgendaItem) -> String {
        switch item {
        case .lesson: return "book.fill"
        case .meeting: return "person.crop.circle.badge.clock"
        case .metMeeting: return "person.crop.circle.badge.checkmark"
        case .scheduledWork: return "clock.fill"
        case .followUp, .groupedFollowUp: return "arrow.uturn.left.circle.fill"
        }
    }

    func nextUpColor(for item: AgendaItem) -> Color {
        switch item {
        case .lesson: return .blue
        case .meeting, .metMeeting: return .teal
        case .scheduledWork: return .orange
        case .followUp, .groupedFollowUp: return .purple
        }
    }
}

// MARK: - Pieces

/// The Next card's one action, with ⌘↩ when nothing else on screen owns it.
struct TodayNextButton: View {
    let title: String
    let shortcut: KeyboardShortcut?
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .keyboardShortcut(shortcut)
            .help(shortcut == nil ? title : "\(title) (⌘↩)")
    }
}

/// The accent border and tint that mark the Next card.
private struct TodayNextHighlight: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content
                .padding(10)
                .surface(
                    UIConstants.CornerRadius.control,
                    fill: Color.accentColor.opacity(UIConstants.OpacityConstants.subtle),
                    stroke: Color.accentColor.opacity(UIConstants.OpacityConstants.prominent),
                    lineWidth: 1.5,
                    style: .continuous
                )
        } else {
            content
        }
    }
}

extension View {
    func todayNextHighlight(_ isOn: Bool) -> some View {
        modifier(TodayNextHighlight(isOn: isOn))
    }
}
