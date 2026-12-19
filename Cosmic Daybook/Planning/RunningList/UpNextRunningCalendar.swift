// UpNextRunningCalendar.swift
// The Up next page's Calendar and Children views. Calendar (plan "Up next
// as day columns", 2026-12-18, after "Up next running list", step 4): the
// school days as columns, three across on the Mac and a big iPad, two below
// a strip of the days on an iPad mini or narrower, scrolling sideways a day
// at a time. Each column stacks the day's lessons as cards in time order
// (`UpNextCalendarDayColumn`), so short ones never overlap; the Away lane
// beside them (the toolbar's Away) names the children with another teacher
// or at an event. Today's tick box is Done for the Day, Today's own sheet
// and move (`UpNextDoneForDay`). Children: each child's lessons ahead, by
// day and time.

import CoreData
import SwiftUI

struct UpNextRunningCalendar: View {
    let list: UpNextRunningList
    let today: Date
    var onOpen: ((UpNextRunningRow) -> Void)?
    /// Up next's ledger, for Done for the Day; nil leaves the tick boxes read-only.
    var ledger: UpNextLedger?
    /// After Done for the Day moves the lessons, or its Undo.
    var onChange: (() -> Void)?

    /// Whether the Away lane shows (the toolbar's Away; on by default).
    static let showsAwayKey = "UpNext.calendarShowsAway"

    @AppStorage(Self.showsAwayKey) private var showsAway = true
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator
    @Environment(\.dependencies) private var dependencies
    @State private var firstShown: Int?
    @State private var doneForProposal: TodayDoneFor.Proposal?
    /// The last Done for the Day from here, for the tick box's undo.
    @State private var doneForReceipt: TodayDoneFor.Receipt?

    private static let spacing: CGFloat = 10
    private static let margin: CGFloat = 12

    /// Three across from 900 points, two from 520, else one.
    static func columnsAcross(width: CGFloat) -> Int {
        width >= 900 ? 3 : (width >= 520 ? 2 : 1)
    }

    private var days: [UpNextCalendarDay] {
        list.days.indices.map { UpNextCalendarDay(list: list, index: $0, today: today) }
    }

    var body: some View {
        GeometryReader { proxy in
            let across = Self.columnsAcross(width: proxy.size.width)
            let width = (proxy.size.width - 2 * Self.margin - CGFloat(across - 1) * Self.spacing) / CGFloat(across)
            let days = days
            VStack(spacing: 6) {
                if across < 3 {
                    UpNextCalendarStrip(days: days, shown: firstShown ?? 0, across: across) { index in
                        withAnimation { firstShown = index }
                    }
                    .padding(.horizontal, Self.margin)
                    .padding(.top, 8)
                }
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: Self.spacing) {
                        ForEach(days, id: \.index) { day in
                            UpNextCalendarDayColumn(
                                day: day, names: list.names, showsAway: showsAway, scrolls: true,
                                onTick: tickAction(day), onOpen: onOpen
                            )
                            .frame(width: max(width, 160))
                            .id(day.index)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $firstShown, anchor: .leading)
                .contentMargins(.horizontal, Self.margin, for: .scrollContent)
                .scrollIndicators(.hidden)
                .padding(.bottom, 8)
            }
        }
        .sheet(item: $doneForProposal) { proposal in
            TodayDoneForSheet(proposal: proposal, offersWrapUp: false) { _ in move(proposal) }
        }
    }

    // MARK: - Done for the Day

    /// Today's tick: Done for the Day, or its Undo once ticked from here.
    private func tickAction(_ day: UpNextCalendarDay) -> (() -> Void)? {
        guard ledger != nil, day.isToday else { return nil }
        if day.isDone { return doneForReceipt.map { receipt in { undo(receipt) } } }
        return { askDoneForDay() }
    }

    private func askDoneForDay() {
        guard let ledger else { return }
        guard let proposal = UpNextDoneForDay.proposal(list: list, ledger: ledger, context: viewContext),
              !proposal.lessons.isEmpty || !proposal.meetings.isEmpty else {
            dependencies.toastService.show("Nothing left to move today")
            return
        }
        doneForProposal = proposal
    }

    private func move(_ proposal: TodayDoneFor.Proposal) {
        guard let ledger else { return }
        do {
            let receipt = try TodayDoneFor.apply(
                proposal, ledger: ledger, context: viewContext, saveCoordinator: saveCoordinator
            )
            doneForReceipt = receipt
            onChange?()
            dependencies.toastService.show(
                proposal.doneLine, type: .success, duration: 8, undoAction: { undo(receipt) }
            )
        } catch {
            dependencies.toastService.showError(
                TodayDoneFor.MoveError.saveFailed.errorDescription ?? "Couldn't move today's lessons. Try again."
            )
        }
    }

    private func undo(_ receipt: TodayDoneFor.Receipt) {
        guard let ledger else { return }
        do {
            try TodayDoneFor.undo(receipt, ledger: ledger, context: viewContext, saveCoordinator: saveCoordinator)
            doneForReceipt = nil
            onChange?()
        } catch {
            dependencies.toastService.showError(
                TodayDoneFor.MoveError.undoSaveFailed.errorDescription ?? "Couldn't undo. Try again."
            )
        }
    }
}

/// The day columns themselves, with no scroll view, so pictures and print
/// can draw them.
struct UpNextRunningCalendarDays: View {
    let list: UpNextRunningList
    let today: Date
    let columnWidth: CGFloat
    /// A click or tap on a lesson's card; nil in pictures and print.
    var onOpen: ((UpNextRunningRow) -> Void)?
    var showsAway = true

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(list.days.indices, id: \.self) { index in
                UpNextCalendarDayColumn(
                    day: UpNextCalendarDay(list: list, index: index, today: today), names: list.names,
                    showsAway: showsAway, onOpen: onOpen
                )
                .frame(width: columnWidth)
            }
        }
    }
}

/// The school days across the top on an iPad mini or narrower: each day's
/// tick, short name and tag; a tap brings it to the first column.
struct UpNextCalendarStrip: View {
    let days: [UpNextCalendarDay]
    /// The first column showing.
    let shown: Int
    let across: Int
    let onPick: (Int) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(days, id: \.index) { day in
                let isShown = (shown..<shown + across).contains(day.index)
                Button {
                    onPick(day.index)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Image(systemName: day.isDone ? "checkmark.square.fill" : "square")
                                .foregroundStyle(day.isDone ? Garden.Subject.biology : Color.secondary)
                            Text(day.day.day.formatted(.dateTime.weekday(.abbreviated).day()))
                                .font(AppTheme.ScaledFont.captionSemibold)
                                .foregroundStyle(day.isToday ? Garden.accent : Garden.ink)
                        }
                        Text(day.fullness.words)
                            .font(AppTheme.ScaledFont.captionSmall.weight(.heavy))
                            .foregroundStyle(day.fullness.textTint)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .background(
                        isShown ? Garden.card : Garden.sidebar.opacity(0.7),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(isShown ? Garden.ink.opacity(0.8) : .clear, lineWidth: 1.5)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(day.name), \(day.fullness.words)\(day.isDone ? ", done for the day" : "")")
                .accessibilityHint("Shows this day first")
            }
        }
    }
}

/// The children away from the room that day, with another teacher or at an
/// event: each with its time, what and who. The guide's own time with a
/// group isn't here; its lessons are in the day.
struct UpNextAwayLane: View {
    let dayName: String
    let groups: [UpNextCalendarGroup]
    let names: [String: String]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Away")
                .font(AppTheme.ScaledFont.captionSmall.weight(.heavy))
                .textCase(.uppercase)
                .foregroundStyle(UpNextCalendarInk.away)
            if groups.isEmpty {
                Text("Everyone in the room")
                    .font(AppTheme.ScaledFont.captionSmall)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                UpNextAwayItem(group: group, names: group.names(names))
            }
        }
        .padding(6)
        .frame(width: 104, alignment: .topLeading)
        .background(
            UpNextCalendarInk.awayWash.opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Away from the room, \(dayName)")
    }
}

/// One group in the Away lane: its time, what it is and who, by first name;
/// a click or tap shows the whole title and every name.
private struct UpNextAwayItem: View {
    let group: UpNextCalendarGroup
    let names: [String]
    @State private var showsAll = false

    private var time: String {
        "\(UpNextRunningWords.time(group.start))–\(UpNextRunningWords.time(group.end))"
    }

    /// "Book Club: A Little Princess" reads "Book Club" here; the popover has it whole.
    private var shortTitle: String {
        let head = group.title.split(separator: ":").first.map(String.init) ?? group.title
        return head.prefix(1).uppercased() + head.dropFirst()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(time).font(AppTheme.ScaledFont.captionSmall.weight(.heavy))
            Text(shortTitle).font(AppTheme.ScaledFont.captionSmallSemibold)
            Text(names.joined(separator: ", ")).font(AppTheme.ScaledFont.captionSmall)
        }
        .foregroundStyle(UpNextCalendarInk.away)
        .fixedSize(horizontal: false, vertical: true)
        .padding(5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            UpNextCalendarInk.awayWash.opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .contentShape(Rectangle())
        .onTapGesture { showsAll = true }
        .help("\(group.title), \(time): \(names.joined(separator: ", "))")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(group.title), \(time), \(names.joined(separator: ", "))")
        .accessibilityAddTraits(.isButton)
        .popover(isPresented: $showsAll) {
            VStack(alignment: .leading, spacing: 6) {
                Text(group.title).font(.headline)
                Text(time).font(.scaled(.subheadline, mac: 14)).foregroundStyle(.secondary)
                ForEach(names, id: \.self) { Text($0) }
            }
            .padding()
            .presentationCompactAdaptation(.popover)
        }
    }
}

struct UpNextRunningChildren: View {
    let list: UpNextRunningList
    let today: Date
    var onOpen: ((UpNextRunningRow) -> Void)?

    private var children: [(id: String, name: String)] {
        Set(list.rows.flatMap(\.children))
            .map { (id: $0, name: list.names[$0] ?? "A child") }
            .sorted { $0.name < $1.name }
    }

    var body: some View {
        List {
            ForEach(children, id: \.id) { child in
                Section(child.name) {
                    ForEach(list.rows.filter { $0.children.contains(child.id) }) { row in
                        HStack {
                            Text(when(row)).monospacedDigit().foregroundStyle(.secondary)
                                .frame(minWidth: 110, alignment: .leading)
                            Text(row.lessonName)
                            Spacer()
                            if row.isGiven {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                    .accessibilityLabel("Given")
                            }
                        }
                        .upNextOpensOnTap(onOpen.map { open in { open(row) } })
                    }
                }
            }
        }
    }

    private func when(_ row: UpNextRunningRow) -> String {
        guard let index = row.timed.dayIndex, list.days.indices.contains(index) else { return "Later" }
        let day = UpNextRunningWords.dayName(list.days[index].day, today: today, calendar: AppCalendar.shared)
        return "\(day) \(UpNextRunningWords.time(of: row.timed))"
    }
}
