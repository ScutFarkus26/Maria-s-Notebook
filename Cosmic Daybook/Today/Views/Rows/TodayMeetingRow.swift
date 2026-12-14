// TodayMeetingRow.swift
// A booked meeting's row among Today's lessons (plan "Meetings at times"):
// its time in teal, "Meeting · Maya S", a line with "10 min", how she
// stands on her rhythm, what it's about and how its time was set, then
// Meet now, Done and Her page, and a … menu. As the next thing to do it is
// drawn as the Next card with her last meeting. A pinned time that passed
// unmet turns amber with the next free time; an overdue child's held time
// moves on to the next free time by itself. On a narrow screen (iPhone,
// iPad mini) the buttons give way to a swipe (Done, Later, Skip) and the
// context menu.

import SwiftUI

struct TodayMeetingRow: View {
    struct Child: Identifiable, Hashable {
        let id: UUID
        let name: String
    }

    /// How its time stands.
    enum TimeState: Hashable {
        /// Set by Danny.
        case pinned
        /// Held ahead of the lessons: she is overdue.
        case held
        /// In a free gap.
        case placed
        /// No free stretch today.
        case noRoom
        /// Overdue, and no free stretch left today: she's the first meeting
        /// of the next school day.
        case nextDay
        /// She is absent, or the guide is out.
        case away
        /// A pinned time passed unmet; the next free stretch, if any.
        case passed(next: Int?)
    }

    /// What the row says.
    struct Model: Hashable {
        var names: String
        var children: [Child]
        var minute: Int?
        var state: TimeState
        /// "Due for a meeting · 12 school days ago", "Met 3 school days ago".
        var rhythmLine = ""
        /// "Met 9 school days ago", for the Next card.
        var lastMet = ""
        var purpose: String?
    }

    /// What the row does.
    struct Actions {
        var meetNow: (UUID) -> Void
        var done: (UUID) -> Void
        var openPage: (UUID) -> Void
        var changeTime: () -> Void
        var letTodayPlace: () -> Void
        var moveDay: () -> Void
        var skip: () -> Void
        var remove: () -> Void
        var pin: (Int) -> Void
        var tomorrow: () -> Void
        /// The next free time after the one it has (swipe's Later); nil when none.
        var later: (() -> Void)?
    }

    let model: Model
    var isNext = false
    var shortcut: KeyboardShortcut?
    let actions: Actions

    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var asking: Ask?

    /// What a group booking asks "who?" for.
    private enum Ask: Identifiable {
        case meet, done, page
        var id: Self { self }
    }

    private var isCompact: Bool { sizeClass == .compact }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                timeColumn
                VStack(alignment: .leading, spacing: 2) {
                    if isNext {
                        Text("Next")
                            .font(AppTheme.ScaledFont.captionSmallSemibold)
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)
                            .tracking(0.5)
                    }
                    Text("Meeting · \(model.names)")
                        .font(isNext ? AppTheme.ScaledFont.calloutSemibold : AppTheme.ScaledFont.callout)
                    Text(detailLine)
                        .font(AppTheme.ScaledFont.caption)
                        .foregroundStyle(.secondary)
                    if isNext, !model.lastMet.isEmpty {
                        Text(model.lastMet)
                            .font(AppTheme.ScaledFont.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if !isCompact || isNext { buttons }
                menu
            }
            if case .passed(let next) = model.state { passedBand(next) }
            if model.state == .noRoom { noRoomBand }
            if model.state == .nextDay { nextDayBand }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(spokenLabel)
        .contextMenu { menuItems }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button("Done") { run(.done) }
                .tint(.teal)
            if let later = actions.later {
                Button("Later", action: later)
                    .tint(.orange)
            }
            Button("Skip", action: actions.skip)
                .tint(.gray)
        }
        .confirmationDialog("Who is it with?", isPresented: isAsking, titleVisibility: .visible) {
            ForEach(model.children) { child in
                Button(child.name.isEmpty ? "A child" : child.name) { answer(child.id) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Meet one child at a time. The others stay booked until they have met.")
        }
    }

    // MARK: - Pieces

    private var timeColumn: some View {
        Text(model.minute.map(MeetingTime.words) ?? "—")
            .font(AppTheme.ScaledFont.calloutSemibold.monospacedDigit())
            .foregroundStyle(timeColor)
            .frame(minWidth: 44, alignment: .leading)
            .accessibilityHidden(true)
    }

    private var timeColor: Color {
        switch model.state {
        case .passed: .orange
        case .noRoom, .nextDay, .away: .secondary
        default: .teal
        }
    }

    private var detailLine: String {
        var parts = ["\(MeetingSettings.lengthMinutes) min"]
        if !model.rhythmLine.isEmpty { parts.append(model.rhythmLine) }
        switch model.state {
        case .pinned: parts.append("pinned")
        case .held: parts.append("overdue · holds time")
        case .away: parts.append("not here today")
        default: break
        }
        if let purpose = model.purpose, !purpose.isEmpty { parts.append("About: \(purpose)") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var buttons: some View {
        if isNext {
            TodayNextButton(title: "Meet now", shortcut: shortcut) { run(.meet) }
        } else {
            Button("Meet now") { run(.meet) }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        Button("Done") { run(.done) }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("She's met: no notes needed")
        if !isCompact {
            Button("Her page") { run(.page) }
                .buttonStyle(.borderless)
                .controlSize(.small)
        }
    }

    private var menu: some View {
        Menu {
            menuItems
        } label: {
            Image(systemName: "ellipsis.circle")
                .accessibilityLabel("More for this meeting")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    @ViewBuilder
    private var menuItems: some View {
        Button("Meet Now", systemImage: "play.fill") { run(.meet) }
        Button("Done, No Notes", systemImage: "checkmark.circle") { run(.done) }
        Divider()
        Button("Change Time…", systemImage: "clock", action: actions.changeTime)
        if model.state == .pinned || isPassed {
            Button("Let Today Place It", systemImage: "wand.and.stars", action: actions.letTodayPlace)
        }
        Button("Move to Another Day…", systemImage: "calendar", action: actions.moveDay)
        Button("Skip This Time", systemImage: "forward", action: actions.skip)
        Divider()
        Button("Open Her Page", systemImage: "person.crop.circle") { run(.page) }
        Button("Remove Meeting", systemImage: "calendar.badge.minus", role: .destructive, action: actions.remove)
    }

    private var isPassed: Bool {
        if case .passed = model.state { return true }
        return false
    }

    private func passedBand(_ next: Int?) -> some View {
        HStack(spacing: 8) {
            Label(
                next.map { "Time passed · next free time is \(MeetingTime.words($0))" }
                    ?? "Time passed · no free time left today",
                systemImage: "clock.badge.exclamationmark"
            )
            .font(AppTheme.ScaledFont.caption)
            .foregroundStyle(.orange)
            Spacer(minLength: 4)
            if let next {
                Button("Move to \(MeetingTime.words(next))") { actions.pin(next) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            Button("Tomorrow", action: actions.tomorrow)
                .buttonStyle(.borderless)
                .controlSize(.small)
        }
        .padding(.leading, 54)
    }

    private var noRoomBand: some View {
        HStack(spacing: 8) {
            Label("No free time today", systemImage: "clock.badge.xmark")
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Button("Move to Tomorrow", action: actions.tomorrow)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.leading, 54)
    }

    private var nextDayBand: some View {
        Label("No free time left today · she'll be the first meeting tomorrow", systemImage: "clock.arrow.circlepath")
            .font(AppTheme.ScaledFont.caption)
            .foregroundStyle(.secondary)
            .padding(.leading, 54)
    }

    private var spokenLabel: String {
        let time = model.minute.map { "at \(MeetingTime.words($0))" } ?? "no time today"
        return "Meeting with \(model.names), \(time). \(detailLine)"
    }

    // MARK: - Who

    private var isAsking: Binding<Bool> {
        Binding(get: { asking != nil }, set: { if !$0 { asking = nil } })
    }

    /// One child: straight on. A group booking asks which child.
    private func run(_ ask: Ask) {
        if model.children.count > 1 {
            asking = ask
        } else if let only = model.children.first {
            perform(ask, only.id)
        }
    }

    private func answer(_ id: UUID) {
        guard let ask = asking else { return }
        asking = nil
        perform(ask, id)
    }

    private func perform(_ ask: Ask, _ id: UUID) {
        switch ask {
        case .meet: actions.meetNow(id)
        case .done: actions.done(id)
        case .page: actions.openPage(id)
        }
    }
}

/// A meeting held today, dimmed in its place: "✓ Met with Maya S · 10:42".
struct TodayMetMeetingRow: View {
    let names: String
    let minute: Int?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(minute.map(MeetingTime.words) ?? "")
                .font(AppTheme.ScaledFont.callout.monospacedDigit())
                .foregroundStyle(.tertiary)
                .frame(minWidth: 44, alignment: .leading)
            Label("Met with \(names)", systemImage: "checkmark")
                .font(AppTheme.ScaledFont.callout)
                .foregroundStyle(.tertiary)
            Spacer()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Met with \(names)" + (minute.map { " at \(MeetingTime.words($0))" } ?? ""))
    }
}
