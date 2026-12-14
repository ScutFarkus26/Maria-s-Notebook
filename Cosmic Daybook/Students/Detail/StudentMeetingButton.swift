// StudentMeetingButton.swift
// The meeting menu in a child's page header (slim sidebar, 2026-12-12;
// a menu since the pills page): "Meeting Thu ▾" when one is booked this week
// or later, "Meeting ▾" when not. Start a meeting now opens the meeting
// itself; Schedule a meeting… opens a small picker of the school week,
// Monday to Friday, with an optional time (plan "Meetings at times": No set
// time lets Today place it), Skip this week and Save.

import CoreData
import Combine
import SwiftUI

struct StudentMeetingButton: View {
    let student: CDStudent
    /// Opens the meeting now (the page's own meeting window or sheet).
    let onStartNow: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @State private var booking: CDScheduledMeeting?
    @State private var isPicking = false

    private var label: String {
        guard let day = booking?.date else { return "Meeting" }
        let calendar = AppCalendar.shared
        if calendar.isDateInToday(day) { return "Meeting today" }
        if let weekEnd = calendar.date(byAdding: .day, value: 6, to: Date()), day < weekEnd {
            return "Meeting " + day.formatted(.dateTime.weekday(.abbreviated))
        }
        return "Meeting " + day.formatted(.dateTime.month(.abbreviated).day())
    }

    var body: some View {
        Menu {
            Button("Start a meeting now", systemImage: "play.circle", action: onStartNow)
            Button("Schedule a meeting…", systemImage: "calendar") { isPicking = true }
        } label: {
            Label(label, systemImage: "person.2")
        }
        .menuIndicator(.visible)
        .fixedSize()
        .help("Start her meeting now, or book or move it this week")
        .popover(isPresented: $isPicking) {
            StudentMeetingWeekPicker(
                studentID: student.id,
                studentName: student.firstName,
                booked: booking?.date,
                onSave: save,
                onSkip: skipThisWeek
            )
        }
        .task(id: student.objectID) { load() }
        .onReceive(
            NotificationCenter.default.publisher(for: .NSManagedObjectContextDidSave).receive(on: RunLoop.main)
        ) { _ in
            load()
        }
    }

    private func load() {
        guard let id = student.id else { return }
        booking = MeetingScheduler.booking(studentID: id, context: viewContext)
    }

    private func save(_ day: Date, minute: Int?) {
        guard let id = student.id else { return }
        let booking = MeetingScheduler.bookMeeting(studentID: id, date: day, minute: minute, context: viewContext)
        // Saving with No set time takes a time off, so Today places it again.
        if minute == nil, booking.meeting.setMinute != nil { booking.meeting.setTime(minute: nil) }
        viewContext.safeSave()
        isPicking = false
        load()
    }

    /// Takes off a meeting booked this week; one booked later stays.
    private func skipThisWeek() {
        isPicking = false
        guard let booking, let id = booking.id, let day = booking.date,
              StudentMeetingWeekPicker.thisWeek().contains(where: { AppCalendar.shared.isDate($0, inSameDayAs: day) })
        else { return }
        MeetingScheduler.clearMeeting(id: id, context: viewContext)
        ToastService.shared.showSuccess("No meeting this week.")
        load()
    }
}

/// Monday to Friday of this week (next week's from Saturday on), a day to
/// pick, and Skip this week / Save.
struct StudentMeetingWeekPicker: View {
    var studentID: UUID?
    let studentName: String
    let booked: Date?
    let onSave: (Date, Int?) -> Void
    let onSkip: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @State private var picked: Date?
    @State private var minute: Int?

    /// The school week's five weekdays, starting Monday.
    static func thisWeek(from today: Date = Date(), calendar: Calendar = AppCalendar.shared) -> [Date] {
        var start = calendar.startOfDay(for: today)
        // Saturday and Sunday look ahead to the coming week.
        while calendar.isDateInWeekend(start) {
            start = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        }
        let weekday = calendar.component(.weekday, from: start) // 2 = Monday
        let monday = calendar.date(byAdding: .day, value: -(weekday - 2), to: start) ?? start
        return (0..<5).compactMap { calendar.date(byAdding: .day, value: $0, to: monday) }
    }

    private var days: [Date] { Self.thisWeek() }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(studentName.isEmpty ? "Meeting this week" : "Meet with \(studentName)")
                .font(.headline)
            HStack(spacing: 8) {
                ForEach(days, id: \.self) { day in
                    dayButton(day)
                }
            }
            if let picked {
                MeetingTimeChips(studentID: studentID, day: picked, minute: $minute)
            }
            HStack {
                Button("Skip this week", action: onSkip)
                Spacer()
                Button("Save") { if let picked { onSave(picked, minute) } }
                    .buttonStyle(.borderedProminent)
                    .disabled(picked == nil)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(minWidth: 340)
        .onAppear {
            picked = booked.flatMap { booked in
                days.first { AppCalendar.shared.isDate($0, inSameDayAs: booked) }
            }
            minute = booked.flatMap { MeetingTime.setMinute(of: $0) }
        }
    }

    private func dayButton(_ day: Date) -> some View {
        let calendar = AppCalendar.shared
        let isPicked = picked.map { calendar.isDate($0, inSameDayAs: day) } == true
        let isPast = day < calendar.startOfDay(for: Date())
        let isSchoolDay = SchoolDayChecker.isSchoolDay(day, using: viewContext)
        return Button { picked = day } label: {
            VStack(spacing: 2) {
                Text(day.formatted(.dateTime.weekday(.abbreviated)))
                    .font(.caption.weight(.semibold))
                Text(day.formatted(.dateTime.day()))
                    .font(.title3.weight(.semibold))
            }
            .frame(minWidth: 48, minHeight: 50)
            .padding(.horizontal, 2)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(isPicked ? Color.accentColor : Color.secondary.opacity(0.12))
            )
            .foregroundStyle(isPicked ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
        .disabled(isPast || !isSchoolDay)
        .opacity(isPast || !isSchoolDay ? 0.4 : 1)
        .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}
