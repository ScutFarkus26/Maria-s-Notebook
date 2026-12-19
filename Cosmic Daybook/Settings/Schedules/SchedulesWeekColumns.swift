//
//  SchedulesWeekColumns.swift
//  Cosmic Daybook
//
//  Settings › Schedules' week as five day columns. Each day's header names
//  the day and its lesson time left ("3 hr 30 free") and selects the day;
//  below it the day's blocks in time order: our class's own dashed grey,
//  other teachers' groups tinted in their lane's color, a change for one
//  date orange. Tapping a block opens it. Where five columns don't fit (a
//  phone, or the Mac's week beside its Block time panel in a narrow
//  window), they scroll sideways.
//

import SwiftUI

struct SchedulesWeekColumns: View {

    /// One school day.
    struct Column: Identifiable {
        let day: Date
        let entries: [SchedulesSettingsWeek.Entry]
        /// "3 hr 30 free", or "No school".
        let freeText: String
        /// The day starts or cleans up at times of its own.
        let hasOwnTimes: Bool
        let isSchoolDay: Bool

        var id: Date { day }
    }

    /// How a block is filled.
    enum BlockStyle {
        case classBlock
        case group(Color)
        case oneDay

        var foreground: Color {
            switch self {
            case .classBlock: .secondary
            case .group(let color): color
            case .oneDay: .orange
            }
        }

        /// The block's fill and edge in `shape`.
        @ViewBuilder
        func background(_ shape: some InsettableShape) -> some View {
            switch self {
            case .classBlock:
                shape.strokeBorder(Color.secondary.opacity(0.55), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
            case .group(let color):
                shape.fill(color.opacity(0.14))
            case .oneDay:
                shape.fill(Color.orange.opacity(0.16))
                    .overlay(shape.strokeBorder(Color.orange.opacity(0.45), lineWidth: 1))
            }
        }
    }

    let columns: [Column]
    let selectedDay: Date?
    let lanesByID: [UUID: TimetableLaneSnapshot]
    let isToday: (Date) -> Bool
    let onSelect: (Date) -> Void
    let onOpen: (SchedulesSettingsWeek.Entry, Date) -> Void

    /// The narrowest a column is drawn side by side with the others.
    static let narrowestColumn: CGFloat = 84

    var body: some View {
        ViewThatFits(in: .horizontal) {
            sideBySide
            scrolling
        }
    }

    /// Every day across the width.
    private var sideBySide: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(columns) { column in
                dayColumn(column)
                    .frame(minWidth: Self.narrowestColumn, idealWidth: Self.narrowestColumn, maxWidth: .infinity)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Days a fixed width apart, scrolled sideways.
    private var scrolling: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(columns) { column in
                    dayColumn(column).frame(width: 150)
                }
            }
            .padding(.vertical, 2)
            .fixedSize(horizontal: false, vertical: true)
        }
        .scrollIndicators(.hidden)
    }

    private func dayColumn(_ column: Column) -> some View {
        let isSelected = selectedDay == column.day
        return VStack(alignment: .leading, spacing: 4) {
            Button { onSelect(column.day) } label: {
                header(column)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityHint("Selects the day for Block Time")
            ForEach(column.entries) { entry in
                Button { onOpen(entry, column.day) } label: {
                    blockLabel(entry)
                }
                .buttonStyle(.plain)
            }
            if column.entries.isEmpty, column.isSchoolDay {
                Text("Nothing blocked")
                    .font(.caption2).foregroundStyle(.tertiary)
                    .padding(.horizontal, 2)
            }
        }
        .padding(6)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isSelected ? Color.primary.opacity(0.05) : Color.secondary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isSelected ? Color.primary.opacity(0.7) : .clear, lineWidth: 1.5)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12))
    }

    private func header(_ column: Column) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Text(column.day.formatted(.dateTime.weekday(.abbreviated).day()))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(isToday(column.day) ? Color.accentColor : .primary)
                if column.hasOwnTimes {
                    Image(systemName: "clock.badge.exclamationmark")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .accessibilityLabel("Its own times")
                }
            }
            Text(column.freeText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 2)
        .padding(.bottom, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func blockLabel(_ entry: SchedulesSettingsWeek.Entry) -> some View {
        let style = style(of: entry)
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        return VStack(alignment: .leading, spacing: 1) {
            Text("\(oneDayMark(entry))\(Text(TimetableDay.clockText(entry.start)).bold()) \(entry.title)")
                .font(.caption)
                .lineLimit(3)
                .minimumScaleFactor(0.85)
            if !entry.who.isEmpty {
                Text(entry.who)
                    .font(.caption2)
                    .lineLimit(1)
                    .opacity(0.85)
            }
        }
        .foregroundStyle(style.foreground)
        .padding(.horizontal, 5)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(style.background(shape))
        .contentShape(shape)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(entry.timeText), \(entry.title)" + (entry.who.isEmpty ? "" : ", \(entry.who)"))
        .accessibilityHint("Opens the block")
    }

    /// A small calendar before a one-day block's time, so it reads apart
    /// from a lane that happens to be orange.
    private func oneDayMark(_ entry: SchedulesSettingsWeek.Entry) -> Text {
        entry.kind == .oneDay ? Text("\(Image(systemName: "calendar")) ") : Text(verbatim: "")
    }

    private func style(of entry: SchedulesSettingsWeek.Entry) -> BlockStyle {
        switch entry.kind {
        case .classBlock: .classBlock
        case .oneDay: .oneDay
        case .group(let laneID): .group(lanesByID[laneID].map(ScheduleLaneColor.color(of:)) ?? .indigo)
        }
    }
}
