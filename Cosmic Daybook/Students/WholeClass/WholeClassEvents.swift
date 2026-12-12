// WholeClassEvents.swift
// The school calendar's events (slim sidebar, 2026-12-12): a line of a day's
// pad (`CDDayPad`, the calendar's note for that day) that starts with a star
// ("★ Field trip") is one event, a special presentation or a trip. The pad's
// other lines stay the calendar's free notes and are not events. Read for Whole class › Coming up and Today's
// running order; written by Add an event. No new data: the pad is the
// calendar's own note.

import CoreData
import SwiftUI

enum WholeClassEvents {
    /// What marks a pad line as an event.
    static let marker = "★"
    struct Event: Identifiable, Hashable {
        let day: Date
        let text: String
        var id: String { "\(day.timeIntervalSinceReferenceDate)-\(text)" }
    }

    /// The events on the school calendar from today through `days` days on.
    static func comingUp(
        in context: NSManagedObjectContext, from start: Date = Date(), days: Int = 28
    ) -> [Event] {
        let first = AppCalendar.startOfDay(start)
        guard let last = AppCalendar.shared.date(byAdding: .day, value: days, to: first) else { return [] }
        let request = CDFetchRequest(CDDayPad.self)
        request.predicate = NSPredicate(format: "day >= %@ AND day <= %@", first as NSDate, last as NSDate)
        request.sortDescriptors = [NSSortDescriptor(keyPath: \CDDayPad.day, ascending: true)]
        return context.safeFetch(request).flatMap { pad -> [Event] in
            guard let day = pad.day else { return [] }
            return lines(of: pad.body).map { Event(day: day, text: $0) }
        }
    }

    /// One day's events.
    static func on(_ day: Date, in context: NSManagedObjectContext) -> [String] {
        lines(of: TodayDataFetcher.fetchDayPad(day: day, context: context)?.body)
    }

    /// The pad's starred lines, without their star.
    private static func lines(of body: String?) -> [String] {
        (body ?? "").split(whereSeparator: \.isNewline)
            .map { String($0).trimmed() }
            .filter { $0.hasPrefix(marker) }
            .map { String($0.dropFirst(marker.count)).trimmed() }
            .filter { !$0.isEmpty }
    }

    /// Adds an event as a new line of the day's pad, and saves.
    @discardableResult
    static func add(_ text: String, on day: Date, in context: NSManagedObjectContext) -> Bool {
        let text = text.trimmed()
        guard !text.isEmpty else { return false }
        let pad = TodayDataFetcher.fetchDayPad(day: day, context: context)
            ?? CDDayPad(context: context, day: AppCalendar.startOfDay(day))
        let body = (pad.body ?? "").trimmed()
        let line = "\(marker) \(text)"
        pad.setBody(body.isEmpty ? line : body + "\n" + line)
        return context.safeSave()
    }

    /// True when a save touched a day pad.
    nonisolated static func touchesDayPads(_ userInfo: [AnyHashable: Any]?) -> Bool {
        guard let userInfo else { return false }
        for key in [NSInsertedObjectsKey, NSUpdatedObjectsKey, NSDeletedObjectsKey] {
            if let objects = userInfo[key] as? Set<NSManagedObject>,
               objects.contains(where: { $0.entity.name == "DayPad" }) {
                return true
            }
        }
        return false
    }
}

/// Add an event: a day and what happens, saved on the school calendar.
struct AddEventSheet: View {
    /// The day the picker starts on.
    var startDay = Date()
    var onSaved: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var viewContext
    @State private var day = Date()
    @State private var text = ""
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("What's happening", text: $text, prompt: Text("Special presentation: the Timeline of Life"))
                DatePicker("Day", selection: $day, displayedComponents: .date)
                if failed {
                    Text("Couldn't save the event. Try again.")
                        .foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Add an event")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        if WholeClassEvents.add(text, on: day, in: viewContext) {
                            onSaved()
                            dismiss()
                        } else {
                            failed = true
                        }
                    }
                    .disabled(text.trimmed().isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 240)
        #endif
        .presentationSizingFitted()
        .onAppear { day = startDay }
    }
}
