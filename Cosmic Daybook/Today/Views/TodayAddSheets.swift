// TodayAddSheets.swift
// What Today's Add menu opens beyond the app's own sheets (slim sidebar,
// 2026-12-12): Add › Meeting (a child and a day), and the day's events drawn
// in the running order with a star. An event is a line on the school
// calendar's note for the day (`WholeClassEvents`).

import CoreData
import SwiftUI

/// Add › Meeting: book a child's meeting on a day, with a time if wanted
/// (plan "Meetings at times"). Given a booking, it changes that one's day
/// and time instead: a meeting row's Change time… and Move to another day….
struct AddMeetingSheet: View {
    var startDay = Date()
    /// The booking to change; nil books a new one.
    var meetingID: UUID?
    /// Up next's running list, for the time chips.
    var list: UpNextRunningList?
    var onDone: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dependencies) private var dependencies
    @State private var studentID: UUID?
    @State private var day = Date()
    @State private var minute: Int?

    private var booking: CDScheduledMeeting? {
        meetingID.flatMap { viewContext.object(CDScheduledMeeting.self, id: $0) }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let booking {
                    LabeledContent("With", value: names(booking))
                } else {
                    Picker("Child", selection: $studentID) {
                        Text("Choose a child").tag(UUID?.none)
                        ForEach(dependencies.roster.enrolled, id: \.objectID) { child in
                            Text(child.fullName).tag(child.id)
                        }
                    }
                }
                DatePicker("Day", selection: $day, displayedComponents: .date)
                MeetingTimeChips(studentID: studentID, day: day, minute: $minute, list: list)
            }
            .formStyle(.grouped)
            .navigationTitle(meetingID == nil ? "Add a meeting" : "Change the meeting")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onDone)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(meetingID == nil ? "Add" : "Save", action: save)
                        .disabled(studentID == nil)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 300)
        #endif
        .presentationSizingFitted()
        .onAppear(perform: start)
    }

    private func start() {
        day = startDay
        guard let booking else { return }
        studentID = booking.allStudentIDs.first.flatMap(UUID.init(uuidString:))
        day = booking.bookedDay ?? startDay
        minute = booking.setMinute
    }

    private func save() {
        if let booking {
            booking.date = MeetingTime.date(day: day, minute: minute)
            viewContext.safeSave()
        } else if let studentID {
            let booked = MeetingScheduler.bookMeeting(
                studentID: studentID, date: day, minute: minute, context: viewContext
            )
            if minute == nil, booked.meeting.setMinute != nil { booked.meeting.setTime(minute: nil) }
            viewContext.safeSave()
        }
        onDone()
    }

    private func names(_ booking: CDScheduledMeeting) -> String {
        let names = booking.allStudentIDs.compactMap(UUID.init(uuidString:))
            .compactMap { dependencies.roster.student(id: $0)?.shortName }
        return names.isEmpty ? "A child" : PresentationSessionSummary.list(names)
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
