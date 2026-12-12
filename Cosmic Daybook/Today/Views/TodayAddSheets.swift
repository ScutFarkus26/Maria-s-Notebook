// TodayAddSheets.swift
// What Today's Add menu opens beyond the app's own sheets (slim sidebar,
// 2026-12-12): Add › Meeting (a child and a day), and the day's events drawn
// in the running order with a star. An event is a line on the school
// calendar's note for the day (`WholeClassEvents`).

import CoreData
import SwiftUI

/// Add › Meeting: book a child's meeting on a day.
struct AddMeetingSheet: View {
    var startDay = Date()
    var onDone: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dependencies) private var dependencies
    @State private var studentID: UUID?
    @State private var day = Date()

    var body: some View {
        NavigationStack {
            Form {
                Picker("Child", selection: $studentID) {
                    Text("Choose a child").tag(UUID?.none)
                    ForEach(dependencies.roster.enrolled, id: \.objectID) { child in
                        Text(child.fullName).tag(child.id)
                    }
                }
                DatePicker("Day", selection: $day, displayedComponents: .date)
            }
            .formStyle(.grouped)
            .navigationTitle("Add a meeting")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onDone)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard let studentID else { return }
                        MeetingScheduler.scheduleMeeting(
                            studentID: studentID, date: AppCalendar.startOfDay(day), context: viewContext
                        )
                        onDone()
                    }
                    .disabled(studentID == nil)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 220)
        #endif
        .presentationSizingFitted()
        .onAppear { day = startDay }
    }
}

/// The day's events at the top of the running order, each with a star. Rows
/// only (a `ForEach` in the Lessons section), so the reading is kept in a
/// small store: one fetch per day, read again when a save touches a day pad.
struct TodayEventRows: View {
    let day: Date

    @Environment(\.managedObjectContext) private var viewContext
    @State private var store = TodayEventsStore()

    var body: some View {
        let events = store.events(on: day, in: viewContext)
        ForEach(Array(events.enumerated()), id: \.offset) { _, event in
            Label {
                Text(event)
                    .font(.body.weight(.medium))
            } icon: {
                Image(systemName: "star.fill")
                    .foregroundStyle(.orange)
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
            .moveDisabled(true)
            .accessibilityLabel("Event: \(event)")
        }
    }
}

@Observable
@MainActor
final class TodayEventsStore {
    private var version = 0
    @ObservationIgnored private var cache: [Date: [String]] = [:]
    @ObservationIgnored private var token: NSObjectProtocol?

    init() {
        token = NotificationCenter.default.addObserver(
            forName: .NSManagedObjectContextDidSave, object: nil, queue: .main
        ) { [weak self] note in
            guard WholeClassEvents.touchesDayPads(note.userInfo) else { return }
            MainActor.assumeIsolated { self?.invalidate() }
        }
    }

    isolated deinit {
        if let token { NotificationCenter.default.removeObserver(token) }
    }

    func events(on day: Date, in context: NSManagedObjectContext) -> [String] {
        _ = version
        let key = AppCalendar.startOfDay(day)
        if let cached = cache[key] { return cached }
        let events = WholeClassEvents.on(key, in: context)
        cache[key] = events
        return events
    }

    private func invalidate() {
        cache.removeAll()
        version += 1
    }
}
