// ThisWeekCard.swift
// Today's This week card (plan "Jewish school add-on", step 5; mockup
// board 3): the parsha, the chag that touches the week, how many of Danny's
// lessons connect, and a Hebrew birthday soon. Tap it for the This week
// sheet. Shown only with the add-on's This week part on.

import CoreData
import SwiftUI

struct ThisWeekCard: View {
    /// The day Today shows; the card shows its week.
    let date: Date
    let onOpen: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.judaicAddOn) private var addOn
    @State private var model: ThisWeekModel?

    private var week: JewishWeek { JewishWeek(containing: date) }

    var body: some View {
        Button(action: onOpen) {
            if let model {
                ThisWeekCardContent(model: model, today: date)
            } else {
                Text("This week").frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the This week sheet")
        .task(id: week) { reload() }
        .onReceive(NotificationCenter.default.publisher(for: .NSManagedObjectContextDidSave)) { note in
            guard (note.object as? NSManagedObjectContext) === viewContext else { return }
            reload()
        }
    }

    private func reload() {
        model = ThisWeekModel.load(week: week, includesBirthdays: addOn.hebrewBirthdays, in: viewContext)
    }
}

/// The card's words, from a model: a plain view, so a picture can draw it.
struct ThisWeekCardContent: View {
    let model: ThisWeekModel
    let today: Date

    private var chagLine: String? {
        guard let chag = model.headlineChag else { return nil }
        if let number = chag.dayNumber(on: today) {
            return "\(chag.chag.name) · day \(number) of \(chag.chag.length)"
        }
        let weekday = Date.FormatStyle(calendar: HebrewParshaService.gregorian).weekday(.wide)
        return today < chag.start ? "\(chag.chag.name) begins \(chag.start.formatted(weekday))" : chag.chag.name
    }

    private var lessonsLine: String {
        let count = model.linked.count
        guard count > 0 else { return "None of your lessons connect yet" }
        let names = model.linked.prefix(3).map(\.lesson.name).joined(separator: ", ")
        return "\(count) of your lessons connect: \(names)\(count > 3 ? "…" : "")"
    }

    private var birthdayLine: String? {
        guard let first = model.birthdays.first else { return nil }
        let weekday = Date.FormatStyle(calendar: HebrewParshaService.gregorian).weekday(.wide)
        return "Hebrew birthday: \(first.name) · \(first.hebrewDay), \(first.day.formatted(weekday))"
            + (model.birthdays.count > 1 ? " and \(model.birthdays.count - 1) more" : "")
    }

    var body: some View {
        HStack(alignment: .top, spacing: AppTheme.Spacing.medium) {
            // Side by side while the lines get room to wrap between words;
            // a narrow column stacks them, so no word breaks in the middle.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: AppTheme.Spacing.medium) {
                    heading.frame(minWidth: 120, alignment: .leading)
                    lines.frame(minWidth: 200, idealWidth: 240, maxWidth: .infinity, alignment: .leading)
                }
                VStack(alignment: .leading, spacing: AppTheme.Spacing.small) {
                    heading
                    lines
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Image(systemName: "chevron.right")
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("THIS WEEK")
                .font(AppTheme.ScaledFont.captionSmallSemibold)
                .foregroundStyle(.secondary)
            Text(model.week.title).font(AppTheme.ScaledFont.titleMedium)
            if let chagLine {
                Text(chagLine).font(AppTheme.ScaledFont.caption).foregroundStyle(Color.accentColor)
            }
        }
    }

    private var lines: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(lessonsLine, systemImage: "book.closed")
            if let birthdayLine {
                Label(birthdayLine, systemImage: "gift")
            }
        }
        .font(AppTheme.ScaledFont.callout)
    }
}
