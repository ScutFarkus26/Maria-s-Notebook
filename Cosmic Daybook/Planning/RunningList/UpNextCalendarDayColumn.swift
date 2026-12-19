// UpNextCalendarDayColumn.swift
// One day of the Up next Calendar (plan "Up next as day columns"): a tick
// box that is Done for the Day, the day and date, a tag and fill bar for how
// full it is, then the day in time order as cards (a subject tab, the time,
// the lesson, the children), the class's blocks folded into one dashed line
// each and the day's meetings in one green line; beside them the Away lane,
// the children with another teacher or at an event. What it shows is worked
// out in `UpNextCalendarDay`, from `UpNextCalendarColumns`' rules.

import SwiftUI

/// What one day column shows, from the list.
struct UpNextCalendarDay {
    enum Entry: Hashable {
        /// A lesson; `struck` once the day is done and it wasn't given.
        case lesson(UpNextRunningRow, struck: Bool)
        case block(UpNextFoldedBlock)
    }

    let index: Int
    let day: UpNextTimingDay
    let isToday: Bool
    let name: String
    /// "Dec 21".
    let date: String
    let isDone: Bool
    /// The day in time order (untimed lessons last).
    let entries: [Entry]
    /// "Meetings: Sarah M, Sarah Z".
    let meetingLine: String?
    /// The lessons Done for the Day moved off, crossed out.
    let moved: [UpNextRunningRow]
    /// "3 not given → moved to Monday".
    let movedLine: String?
    let away: [UpNextCalendarGroup]
    let fullness: UpNextDayFullness
    let fill: Double
    /// "7 lessons", "6 given".
    let count: String

    init(list: UpNextRunningList, index: Int, today: Date, calendar: Calendar = AppCalendar.shared) {
        let day = list.days[index]
        let start = calendar.startOfDay(for: day.day)
        self.index = index
        self.day = day
        isToday = calendar.isDate(day.day, inSameDayAs: today)
        name = UpNextRunningWords.dayName(day.day, today: today, calendar: calendar)
        date = day.day.formatted(.dateTime.month(.abbreviated).day())
        let doneTokens = list.doneDays[start]
        isDone = doneTokens != nil
        // Its lessons, and on today any plan still waiting for an answer
        // after clean-up (untimed then).
        let timed = list.rows(onDay: index)
        let waiting = isToday ? list.rows.filter { row in
            row.timed.dayIndex == nil && !row.isGiven
                && row.plannedDay.map { calendar.isDate($0, inSameDayAs: start) } == true
        } : []
        let lessons = timed + waiting
        let isDone = isDone
        let lessonEntries = lessons.map { (start: $0.timed.dayIndex == nil ? Int.max : $0.timed.start,
                                           entry: Entry.lesson($0, struck: isDone && !$0.isGiven && !$0.isStarted)) }
        let blockEntries = UpNextCalendarColumns.blocks(on: day).map { (start: $0.start, entry: Entry.block($0)) }
        entries = (lessonEntries + blockEntries).enumerated()
            .sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }
            .map(\.element.entry)
        meetingLine = UpNextCalendarWords.meetings((list.meetings[start] ?? []).map { list.names[$0] ?? "A child" })
        let moved = (doneTokens ?? []).compactMap { token in
            list.rows.first { $0.token.sameLesson(as: token) && $0.timed.dayIndex != index && !$0.isGiven }
        }
        self.moved = moved
        if moved.isEmpty {
            movedLine = nil
        } else {
            let next = list.days.indices.contains(index + 1)
                ? TodayBumpDay.name(for: list.days[index + 1].day, today: today, calendar: calendar)
                : "the next school day"
            movedLine = UpNextCalendarWords.notGiven(moved.count, movedTo: next)
        }
        away = UpNextCalendarColumns.away(on: day)
        let shape = UpNextCalendarColumns.fullness(
            on: day, lessons: timed.map { (start: $0.timed.start, end: $0.timed.end) }, isDone: isDone
        )
        fullness = shape.tag
        fill = shape.fill
        count = isDone
            ? "\(lessons.filter(\.isGiven).count) given"
            : UpNextCalendarWords.lessons(lessons.count)
    }
}

/// One day column. `scrolls` puts the day's cards in their own scroll view
/// (the page); pictures and print draw it whole.
struct UpNextCalendarDayColumn: View {
    let day: UpNextCalendarDay
    let names: [String: String]
    var showsAway = true
    var scrolls = false
    /// The tick box: nil when it can't be ticked here (a day ahead, or
    /// pictures). Done for the Day works on today only.
    var onTick: (() -> Void)?
    var onOpen: ((UpNextRunningRow) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            if scrolls {
                ScrollView(.vertical) { content }
                    .scrollIndicators(.hidden)
            } else {
                content
            }
        }
        .padding(10)
        .background(Garden.sidebar.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                UpNextDayTick(isDone: day.isDone, dayName: day.name, onTick: onTick)
                Text(day.name)
                    .font(AppTheme.ScaledFont.bodySemibold)
                    .foregroundStyle(day.isToday ? Garden.accent : Garden.ink)
                Text(day.date)
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            HStack(spacing: 6) {
                UpNextFullnessTag(fullness: day.fullness)
                Text(day.count)
                    .font(AppTheme.ScaledFont.captionSmall)
                    .foregroundStyle(.secondary)
            }
            UpNextFillBar(fill: day.fill, tint: day.fullness.tint)
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: - The day

    private var content: some View {
        HStack(alignment: .top, spacing: 6) {
            VStack(alignment: .leading, spacing: 5) {
                if let line = day.meetingLine {
                    UpNextCalendarLine(text: line, style: .meetings)
                }
                ForEach(Array(day.entries.enumerated()), id: \.offset) { _, entry in
                    switch entry {
                    case .lesson(let row, let struck):
                        UpNextCalendarCard(row: row, struck: struck, onOpen: onOpen)
                    case .block(let block):
                        UpNextCalendarLine(
                            text: "\(UpNextRunningWords.time(block.start)) \(block.title)", style: .block,
                            help: "\(UpNextRunningWords.time(block.start))–\(UpNextRunningWords.time(block.end)) "
                                + block.title
                        )
                    }
                }
                ForEach(day.moved) { row in
                    UpNextCalendarCard(row: row, struck: true, showsTime: false, onOpen: onOpen)
                }
                if let line = day.movedLine {
                    UpNextCalendarLine(text: line, style: .moved)
                }
                if day.entries.isEmpty, day.moved.isEmpty, day.meetingLine == nil {
                    Text("Nothing planned")
                        .font(AppTheme.ScaledFont.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            if showsAway {
                UpNextAwayLane(dayName: day.name, groups: day.away, names: names)
            }
        }
    }
}

// MARK: - Pieces

/// The tick box: Done for the Day. A day already done shows ticked.
private struct UpNextDayTick: View {
    let isDone: Bool
    let dayName: String
    let onTick: (() -> Void)?

    private var helpText: String {
        switch (isDone, onTick != nil) {
        case (true, true): "Undo Done for the Day"
        case (true, false): "This day is already done"
        case (false, true): "Done for the Day…"
        case (false, false): "Done for the Day works on today only"
        }
    }

    var body: some View {
        Button {
            onTick?()
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isDone ? Garden.Subject.biology : Garden.card)
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(isDone ? Garden.Subject.biology : Color.secondary, lineWidth: 1.5)
                if isDone {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 20, height: 20)
            // A 44-point target without pushing the day's name away.
            .contentShape(Rectangle().inset(by: -12))
        }
        .buttonStyle(.plain)
        .disabled(onTick == nil)
        .opacity(onTick == nil && !isDone ? 0.45 : 1)
        .help(helpText)
        .accessibilityLabel("Done for the Day, \(dayName)")
        .accessibilityHint(helpText)
        .accessibilityValue(isDone ? "Done" : "Not done")
    }
}

extension UpNextDayFullness {
    /// Orange when full, amber when nearly, green with time to spare.
    var tint: Color {
        switch self {
        case .full: Garden.accent
        case .almostFull: Garden.Subject.math
        case .free, .done: Garden.Subject.biology
        }
    }

    /// The tag's words: the tint, darker on light paper so small text reads.
    var textTint: Color {
        switch self {
        case .full: UpNextCalendarInk.full
        case .almostFull: UpNextCalendarInk.almostFull
        case .free, .done: UpNextCalendarInk.free
        }
    }
}

/// Small text on the Calendar's tinted lines and tags: the Garden tints,
/// darker in light mode (4.5:1 on their own wash), as they are in dark.
enum UpNextCalendarInk {
    static let full = Color(light: rgb(0x9A3A16), dark: rgb(0xF08A5F))
    static let almostFull = Color(light: rgb(0x7A4E00), dark: rgb(0xF0B33A))
    static let free = Color(light: rgb(0x2F6B42), dark: rgb(0x7CC46C))
    static let meetings = Color(light: rgb(0x17614F), dark: rgb(0x4CC3AE))
    static let away = Color(light: rgb(0x3E3F86), dark: rgb(0xA9AAF0))
    static let awayWash = Color(light: rgb(0x6466B8), dark: rgb(0x8C8EE0))

    private static func rgb(_ hex: UInt32) -> Color {
        Color(
            .sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

private struct UpNextFullnessTag: View {
    let fullness: UpNextDayFullness

    var body: some View {
        Text(fullness.words)
            .font(AppTheme.ScaledFont.captionSmall.weight(.heavy))
            .foregroundStyle(fullness.textTint)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(fullness.tint.opacity(0.16), in: Capsule())
            .fixedSize()
    }
}

private struct UpNextFillBar: View {
    let fill: Double
    let tint: Color

    var body: some View {
        Capsule()
            .fill(Color.secondary.opacity(0.16))
            .frame(height: 5)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule().fill(tint).frame(width: proxy.size.width * fill)
                }
            }
            .accessibilityHidden(true)
    }
}

/// One lesson: its subject's tab, the time, the name and who.
private struct UpNextCalendarCard: View {
    let row: UpNextRunningRow
    var struck = false
    var showsTime = true
    var onOpen: ((UpNextRunningRow) -> Void)?

    private var tint: Color {
        row.subject.map { AppColors.color(forArea: $0.title) } ?? Color.secondary
    }

    private var time: String? {
        guard showsTime, row.timed.dayIndex != nil else { return nil }
        return UpNextRunningWords.time(of: row.timed)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            RoundedRectangle(cornerRadius: 3)
                .fill(tint)
                .frame(width: 5)
            VStack(alignment: .leading, spacing: 1) {
                Group {
                    if let time {
                        Text("\(Text(time).foregroundStyle(.secondary)) \(row.lessonName)")
                    } else {
                        Text(row.lessonName)
                    }
                }
                .font(AppTheme.ScaledFont.captionSemibold)
                .strikethrough(struck)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                Text(row.childNames)
                    .font(AppTheme.ScaledFont.captionSmall)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if row.isGiven {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(Garden.Subject.biology)
                    .accessibilityLabel("Given")
            }
        }
        .padding(.vertical, 6)
        .padding(.leading, 6)
        .padding(.trailing, 8)
        .fixedSize(horizontal: false, vertical: true)
        .background(Garden.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
        .opacity(struck ? 0.5 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityValue(struck ? "Not given" : "")
        .upNextOpensOnTap(onOpen.map { open in { open(row) } })
    }
}

/// A slim line: the folded blocks (dashed), the meetings (green), or what
/// Done for the Day moved (amber).
private struct UpNextCalendarLine: View {
    enum Style { case block, meetings, moved }

    let text: String
    let style: Style
    var help: String?

    var body: some View {
        Text(text)
            .font(AppTheme.ScaledFont.captionSmall.weight(style == .block ? .regular : .semibold))
            .foregroundStyle(foreground)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
                switch style {
                case .block:
                    shape.strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                case .meetings:
                    shape.fill(Garden.Subject.geometry.opacity(0.14))
                case .moved:
                    shape.fill(Garden.Subject.math.opacity(0.14))
                }
            }
            .help(help ?? text)
    }

    private var foreground: AnyShapeStyle {
        switch style {
        case .block: AnyShapeStyle(.secondary)
        case .meetings: AnyShapeStyle(UpNextCalendarInk.meetings)
        case .moved: AnyShapeStyle(UpNextCalendarInk.almostFull)
        }
    }
}
