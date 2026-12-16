// UpNextRunningCalendar.swift
// The Up next page's Calendar and Children views (plan "Up next running
// list", step 4). Calendar: the school days side by side, three and the
// start of a fourth, scrolling sideways; each day runs from its start to
// clean-up with the class's blocks in gray, the lessons at their times, and
// a lane beside it for the children's groups (Kodesh, Book Club), each
// naming who is in it, side by side where they overlap. Children: each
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
    /// The groups lane: about a third of the column, wide enough for a title
    /// and a few first names.
    static func laneWidth(for columnWidth: CGFloat) -> CGFloat {
        min(max(columnWidth * 0.36, 84), 130)
    }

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
                .frame(width: width - Self.laneWidth(for: width) - 4, height: height)
                groupsLane(day, width: Self.laneWidth(for: width))
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .frame(width: width, alignment: .leading)
    }

    /// The children's groups that day, each naming who is in it; one that
    /// starts while another still shows goes just below it.
    private func groupsLane(_ day: UpNextTimingDay, width: CGFloat) -> some View {
        UpNextGroupsLaneLayout {
            ForEach(Array(UpNextCalendarGroups.layout(day.childrenBusy, within: day.start...max(day.start, day.cleanUp)).enumerated()), id: \.offset) { _, group in
                UpNextCalendarGroupBox(
                    group: group, names: group.names(list.names),
                    minHeight: max(CGFloat(group.end - group.start) * Self.pointsPerMinute, 14)
                )
                .layoutValue(key: UpNextGroupTime.self, value: y(group.start))
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .background(Color.secondary.opacity(0.03))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Children's groups")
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

/// One group in the Calendar's groups lane: its title and who is in it, as
/// many names as fit; a click or tap shows them all with the time.
private struct UpNextCalendarGroupBox: View {
    let group: UpNextCalendarGroup
    let names: [String]
    /// Its time's height: the box is at least this tall, taller when its names need it.
    let minHeight: CGFloat
    @State private var showsAll = false

    private var time: String {
        "\(UpNextRunningWords.time(group.start))–\(UpNextRunningWords.time(group.end))"
    }

    /// "Book Club: A Little Princess" reads "Book Club" in the box; the
    /// popover has it whole.
    private var shortTitle: String {
        let head = group.title.split(separator: ":").first.map(String.init) ?? group.title
        return head.prefix(1).uppercased() + head.dropFirst()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(shortTitle)
                .font(AppTheme.ScaledFont.captionSmall.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            Text(names.joined(separator: ", "))
                .font(AppTheme.ScaledFont.captionSmall)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(3)
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
        .background(Color.indigo.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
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
