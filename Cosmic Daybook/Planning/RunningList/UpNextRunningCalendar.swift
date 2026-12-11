// UpNextRunningCalendar.swift
// The Up next page's Calendar and Children views (plan "Up next running
// list", step 4). Calendar: the school days side by side, three and the
// start of a fourth, scrolling sideways; each day runs from its start to
// clean-up with the class's blocks in gray, the lessons at their times, and
// a narrow lane beside it for the children's groups (Kodesh). Children: each
// child's lessons ahead, by day and time.

import SwiftUI

struct UpNextRunningCalendar: View {
    let list: UpNextRunningList
    let today: Date
    var onOpen: ((UpNextRunningRow) -> Void)?

    var body: some View {
        GeometryReader { proxy in
            // Three days and the start of a fourth, so it's plain there's more.
            ScrollView([.horizontal, .vertical]) {
                UpNextRunningCalendarDays(
                    list: list, today: today, columnWidth: max((proxy.size.width - 16) / 3.35, 220),
                    onOpen: onOpen
                )
                .padding(8)
            }
        }
    }
}

/// The day columns themselves, with no scroll view, so pictures can draw them.
struct UpNextRunningCalendarDays: View {
    let list: UpNextRunningList
    let today: Date
    let columnWidth: CGFloat
    /// A click or tap on a lesson's box; nil in pictures and print.
    var onOpen: ((UpNextRunningRow) -> Void)?

    static let pointsPerMinute: CGFloat = 1.5
    static let laneWidth: CGFloat = 58

    private var firstMinute: Int { list.days.map(\.start).min() ?? 525 }
    private var lastMinute: Int { (list.days.map(\.cleanUp).max() ?? 915) + 30 }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(Array(list.days.enumerated()), id: \.offset) { index, day in
                column(index: index, day: day, width: columnWidth)
            }
        }
    }

    private func column(index: Int, day: UpNextTimingDay, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(UpNextRunningWords.dayName(day.day, today: today, calendar: AppCalendar.shared))
                .font(AppTheme.ScaledFont.bodySemibold)
            Text("\(UpNextRunningWords.time(day.start))–\(UpNextRunningWords.time(day.cleanUp))")
                .font(AppTheme.ScaledFont.captionSmall)
                .foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 4) {
                ZStack(alignment: .topLeading) {
                    Color.secondary.opacity(0.05)
                    ForEach(Array((day.classBlocks + day.guideBusy).enumerated()), id: \.offset) { _, block in
                        blockBox(block.title, start: block.start, end: block.end, tint: .gray)
                    }
                    ForEach(list.rows(onDay: index)) { row in
                        lessonBox(row)
                    }
                }
                .frame(width: width - Self.laneWidth - 4, height: height)
                ZStack(alignment: .topLeading) {
                    Color.secondary.opacity(0.03)
                    ForEach(Array(groups(day).enumerated()), id: \.offset) { _, block in
                        blockBox(block.title, start: block.start, end: block.end, tint: .indigo)
                    }
                }
                .frame(width: Self.laneWidth, height: height)
                .accessibilityLabel("Children's groups")
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .frame(width: width, alignment: .leading)
    }

    /// The children's groups that day, each once (a group lists every child).
    private func groups(_ day: UpNextTimingDay) -> [UpNextBusy] {
        var seen = Set<String>()
        return day.childrenBusy.filter { seen.insert("\($0.title)|\($0.start)|\($0.end)").inserted }
    }

    private var height: CGFloat { CGFloat(lastMinute - firstMinute) * Self.pointsPerMinute }

    private func y(_ minute: Int) -> CGFloat { CGFloat(minute - firstMinute) * Self.pointsPerMinute }

    private func blockBox(_ title: String, start: Int, end: Int, tint: Color) -> some View {
        Text(title)
            .font(AppTheme.ScaledFont.captionSmall)
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .padding(3)
            .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
            .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
            .frame(height: max(CGFloat(end - start) * Self.pointsPerMinute, 12))
            .offset(y: y(start))
    }

    private func lessonBox(_ row: UpNextRunningRow) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("\(UpNextRunningWords.time(of: row.timed)) \(row.lessonName)")
                .font(AppTheme.ScaledFont.caption)
                .lineLimit(1)
            Text(row.childNames)
                .font(AppTheme.ScaledFont.captionSmall)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(4)
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .background(
            (row.isGiven ? Color.green : Color.accentColor).opacity(row.timed.isEstimate ? 0.15 : 0.3),
            in: RoundedRectangle(cornerRadius: 4)
        )
        .frame(height: max(CGFloat(row.timed.end - row.timed.start) * Self.pointsPerMinute, 18))
        .accessibilityElement(children: .combine)
        .upNextOpensOnTap(onOpen.map { open in { open(row) } })
        .offset(y: y(row.timed.start))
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
