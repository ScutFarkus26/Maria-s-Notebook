// StudentMeetingsCard.swift
// The Meetings card on a child's page (slim sidebar, 2026-12-12): Meetings
// left the sidebar, so her page says when she is next due, when she was last
// met, and has Reschedule and Meet now. Her past meetings are in Notes ›
// Meetings; Today's running order still shows the day's meetings.

import CoreData
import Combine
import SwiftUI

struct StudentMeetingsCard: View {
    let student: CDStudent
    let onMeetNow: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @State private var booked: Date?
    @State private var lastHeld: Date?
    @State private var isRescheduling = false

    private var status: MeetingRhythmStatus {
        let since = lastHeld.map {
            SchoolCalendarService.shared.schoolDaysSinceCreation(createdAt: $0, using: viewContext)
        }
        return MeetingRhythm.status(
            lastHeld: lastHeld, schoolDaysSince: since, choice: MeetingRhythm.choice(for: student),
            isNew: MeetingRhythm.isNew(student)
        )
    }

    var body: some View {
        OverviewCard(title: "Meetings") {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(nextLine)
                        .font(.headline)
                    MeetingRhythmStatusLine(status: status)
                }
                Spacer(minLength: 8)
                if student.isEnrolled {
                    Button("Reschedule") { isRescheduling = true }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button("Meet now", action: onMeetNow)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
            }
        }
        .task(id: student.objectID) { load() }
        .onReceive(NotificationCenter.default.publisher(for: .NSManagedObjectContextDidSave).receive(on: RunLoop.main)) { _ in
            load()
        }
        .sheet(isPresented: $isRescheduling) {
            MeetingDatePickerSheet(studentName: student.firstName) { date in
                guard let id = student.id else { return }
                MeetingScheduler.scheduleMeeting(studentID: id, date: date, context: viewContext)
                load()
            }
        }
    }

    /// "Next: Thursday, Dec 17", or when she is due with nothing booked.
    private var nextLine: String {
        if let booked {
            return "Next: " + booked.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        }
        if status.rhythmDays == nil { return "Meetings off" }
        return status.isDue ? "Due now, not booked" : "Nothing booked"
    }

    private func load() {
        guard let id = student.id else { return }
        booked = MeetingScheduler.booking(studentID: id, context: viewContext)?.date
        lastHeld = MeetingRhythm.lastHeldMeetings(for: [id], in: viewContext)[id]
    }
}
