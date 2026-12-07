// MeetingRhythmViews.swift
// The meeting rhythm on screen (plan "Meeting rhythm and work chart"): its
// words, the picker on a child's Edit form and her Meetings page, and the
// Meetings page's card with her standing.

import CoreData
import SwiftUI

/// The rhythm's words, the same on the roster, the Meetings page and Today.
nonisolated enum MeetingRhythmText {
    /// "Met today", "Met yesterday", "Met 8 school days ago", "Never met this
    /// year", "Meetings off".
    static func met(_ status: MeetingRhythmStatus) -> String {
        guard status.rhythmDays != nil else { return "Meetings off" }
        guard let days = status.schoolDaysSince, status.lastHeld != nil else { return "Never met this year" }
        return "Met " + ago(days)
    }

    /// The roster column's cell: "today", "8 school days ago", "never this year", "off".
    static func cell(_ status: MeetingRhythmStatus) -> String {
        guard status.rhythmDays != nil else { return "Off" }
        guard let days = status.schoolDaysSince, status.lastHeld != nil else { return "Never this year" }
        return ago(days)
    }

    /// For VoiceOver: the line, with "due for a meeting" when she is.
    static func spoken(_ status: MeetingRhythmStatus) -> String {
        status.isDue ? met(status) + ", due for a meeting" : met(status)
    }

    /// "Due: every 2 weeks", "Every 2 weeks", for under a name on Today.
    static func dueLine(_ status: MeetingRhythmStatus) -> String {
        if status.isNeverMetThisYear { return "Not met yet this year" }
        guard let rhythm = status.rhythmDays, let days = status.schoolDaysSince else { return "" }
        return "\(ago(days).capitalizedFirst) · \(MeetingRhythm.words(schoolDays: rhythm, capitalized: false))"
    }

    private static func ago(_ days: Int) -> String {
        switch days {
        case ..<1: "today"
        case 1: "1 school day ago"
        default: "\(days) school days ago"
        }
    }
}

nonisolated private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

/// Default / Every week / … / Off. The default names what it is for her.
struct MeetingRhythmPicker: View {
    @Binding var selection: MeetingRhythmChoice
    let isNew: Bool
    var label = "Meetings"

    var body: some View {
        Picker(label, selection: $selection) {
            ForEach(MeetingRhythmChoice.allCases) { choice in
                Text(choice == .standard ? MeetingRhythm.defaultTitle(isNew: isNew) : choice.title).tag(choice)
            }
        }
    }
}

/// The Meetings page's rhythm: the picker, saved as soon as it changes, and
/// how she stands ("Met 8 school days ago", with the warning when she is due).
struct MeetingRhythmCard: View {
    let student: CDStudent
    /// Her newest finished meeting, as the page already holds it.
    let lastHeld: Date?

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator
    @State private var failure: String?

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
        let status = status
        VStack(alignment: .leading, spacing: 8) {
            MeetingRhythmPicker(
                selection: Binding(get: { MeetingRhythm.choice(for: student) }, set: save),
                isNew: MeetingRhythm.isNew(student),
                label: "Meet \(student.firstName)"
            )
            MeetingRhythmStatusLine(status: status)
            if let failure {
                Text(failure).font(.caption).foregroundStyle(.red)
            }
        }
    }

    private func save(_ choice: MeetingRhythmChoice) {
        guard MeetingRhythm.set(choice, on: student) else { return }
        if saveCoordinator.save(viewContext, reason: "Meeting rhythm", alertOnFailure: false) {
            failure = nil
        } else {
            viewContext.rollback()
            failure = "Couldn't save the meeting rhythm. Try again."
        }
    }
}

/// "Met 8 school days ago", with a warning symbol and darker orange text
/// when she is due, never color alone.
struct MeetingRhythmStatusLine: View {
    let status: MeetingRhythmStatus

    var body: some View {
        HStack(spacing: 4) {
            if status.isDue { RosterOverdueMark() }
            Text(MeetingRhythmText.met(status) + (status.isDue ? " · due" : ""))
        }
        .font(.subheadline.weight(status.isDue ? .semibold : .regular))
        .foregroundStyle(status.isDue ? RosterStyle.overdue : .secondary)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(MeetingRhythmText.spoken(status))
    }
}
