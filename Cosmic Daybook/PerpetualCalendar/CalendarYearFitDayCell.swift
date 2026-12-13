// CalendarYearFitDayCell.swift
// One day of the whole-year calendar, where every row is only as tall as the
// window allows.

import SwiftUI

/// One day of the whole-year grid (`CalendarGridView(fitsYear: true)`): the day
/// number and one line of what's on the day. Clicking the day opens its note in
/// a popover, with the rest of the day (events, deadlines, holiday, parsha)
/// listed under it; hovering shows the whole day as a tooltip.
struct CalendarYearFitDayCell: View {
    let cellID: CellID
    let isToday: Bool
    let isNonSchool: Bool
    /// Everything on the day, most important first: the row shows the first
    /// after the day number, the tooltip all of them, and the popover all but
    /// the note (which is in its text field).
    let items: [Item]
    let isEditing: Bool
    @Binding var editText: String
    let onBeginEdit: () -> Void
    let onCommit: () -> Void

    @FocusState private var isFieldFocused: Bool

    struct Item: Hashable {
        enum Kind { case note, holiday, event, todo, parsha }
        var text: String
        var kind: Kind
    }

    var body: some View {
        // A button, so Full Keyboard Access can reach and open the day.
        Button(action: onBeginEdit) {
            HStack(spacing: 3) {
                dayNumber
                if let line = items.first {
                    Text(line.text)
                        .font(.system(.caption2, design: .rounded))
                        .foregroundStyle(style(for: line.kind))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(rowFill)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tooltip)
        .accessibilityLabel(accessibilityText)
        .popover(isPresented: editingBinding, arrowEdge: .trailing) {
            editor
        }
    }

    // MARK: - Row

    private var dayNumber: some View {
        Text("\(cellID.day)")
            .font(.system(.caption2, design: .rounded).monospacedDigit())
            .foregroundStyle(
                isToday
                    ? Color.white
                    : (isNonSchool ? Color.red.opacity(UIConstants.OpacityConstants.half) : Color.secondary)
            )
            .frame(minWidth: 16, minHeight: 15)
            .background {
                if isToday {
                    Capsule().fill(Color.accentColor)
                }
            }
    }

    /// Days off tinted red, weekends a faint grey, so the weeks read at a glance.
    private var rowFill: Color {
        if isNonSchool { return Color.red.opacity(0.07) }
        if isWeekend { return Color.primary.opacity(0.035) }
        return .clear
    }

    private func style(for kind: Item.Kind) -> AnyShapeStyle {
        switch kind {
        case .note: AnyShapeStyle(CalendarDayText.noteStyle(isHoliday: false, isNonSchool: isNonSchool))
        case .holiday: AnyShapeStyle(CalendarDayText.noteStyle(isHoliday: true, isNonSchool: isNonSchool))
        case .event: AnyShapeStyle(Color.blue)
        case .todo: AnyShapeStyle(Color.orange)
        case .parsha: AnyShapeStyle(Color.red.opacity(UIConstants.OpacityConstants.half))
        }
    }

    // MARK: - Popover

    private var editingBinding: Binding<Bool> {
        Binding(
            get: { isEditing },
            set: { isShown in if !isShown { onCommit() } }
        )
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(dateTitle)
                .font(.headline)
            TextField("Note for this day", text: $editText, axis: .vertical)
                .lineLimit(3...8)
                .textFieldStyle(.bordered)
                .textInputBorderShape(.roundedRectangle)
                .focused($isFieldFocused)
                .onSubmit(onCommit)
            ForEach(items.filter { $0.kind != .note }, id: \.self) { item in
                Text(item.text)
                    .font(.caption)
                    .foregroundStyle(style(for: item.kind))
                    .lineLimit(2)
            }
        }
        .padding(12)
        .frame(width: 280)
        .onAppear { isFieldFocused = true }
    }

    // MARK: - Text

    private var date: Date? {
        var comps = DateComponents()
        comps.year = cellID.year
        comps.month = cellID.month
        comps.day = cellID.day
        return AppCalendar.shared.date(from: comps)
    }

    private var isWeekend: Bool {
        guard let date else { return false }
        let weekday = AppCalendar.shared.component(.weekday, from: date)
        return weekday == 1 || weekday == 7
    }

    private var dateTitle: String {
        date?.formatted(.dateTime.weekday(.wide).month(.wide).day()) ?? ""
    }

    private var allLines: [String] { items.map(\.text) }

    private var tooltip: String {
        ([dateTitle] + allLines).joined(separator: "\n")
    }

    private var accessibilityText: String {
        var parts = [dateTitle]
        if isToday { parts.append("Today") }
        if isNonSchool { parts.append("No school") }
        return (parts + allLines).joined(separator: ", ")
    }
}
