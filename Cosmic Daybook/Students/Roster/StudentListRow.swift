import SwiftUI
import CoreData

/// A row in the iPhone and iPad roster.
///
/// The child's avatar and name, "Upper · 2nd year" under it, and one line
/// that puts today and her lessons together: "Here · Next: Bead chains Thu",
/// or "Absent · ⚠ Last lesson 7 days ago" when she is overdue. The warning
/// rule is the Mac table's (`RosterSignalRules`). The sort adds a labeled
/// trailing value (an age, a birthday) only when it orders by one.
struct StudentListRow: View {
    let student: CDStudent
    let sortOrder: SortOrder
    /// Nil for a former student, whose row shows that status instead.
    let signals: StudentSignals?
    var onAddObservation: (() -> Void)?
    var onGiveLesson: (() -> Void)?
    /// The moment the row is read at; a parameter so pictures and tests can fix it.
    var now = Date()

    @Environment(\.calendar) private var calendar
    @Environment(\.judaicAddOn) private var addOn

    private var birthdays: [String] {
        RosterSignalText.soonBirthdays(
            of: student, calendar: calendar, today: now, includesHebrew: addOn.hebrewBirthdays
        )
    }

    // MARK: - Body

    var body: some View {
        HStack(spacing: 12) {
            StudentAvatarView(student: student, size: 40)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(student.fullName)
                        .font(AppTheme.ScaledFont.bodySemibold)
                        .foregroundStyle(student.hasLeft() ? .secondary : .primary)
                        .lineLimit(1)
                        .layoutPriority(1)
                    ForEach(birthdays, id: \.self) { birthday in
                        RosterTag(text: birthday, tint: .orange)
                    }
                }
                Text(student.levelAndYearShort(on: now, calendar: calendar))
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                // Two lines on a narrow phone, so an overdue mark at the end is never cut off.
                signalLine
                    .font(AppTheme.ScaledFont.caption)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            if !student.hasLeft(), let accessory = sortAccessory {
                Text(accessory)
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 8)
        .contentShape(Rectangle())
        .hoverableRow()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityDescription)
        .contextMenu {
            StudentRowMenu(student: student, onAddObservation: onAddObservation, onGiveLesson: onGiveLesson)
        }
    }

    // MARK: - Pieces

    /// "Here · Next: Bead chains Thu · ⚠ Never observed".
    @ViewBuilder
    private var signalLine: some View {
        if let signals {
            signalText(signals)
        } else {
            Text(student.isTransferred ? "Transferred" : "Withdrawn")
                .foregroundStyle(.tertiary)
        }
    }

    private func signalText(_ signals: StudentSignals) -> Text {
        let parts = RosterSignalText.compactParts(signals, now: now, calendar: calendar)
        var pieces: [Text] = []
        if let today = parts.today {
            pieces.append(
                Text(today)
                    .foregroundStyle(RosterStyle.color(RosterSignalText.tone(signals.presence)))
                    .fontWeight(.semibold)
            )
        }
        pieces.append(overdueText(parts.lesson, overdue: parts.lessonOverdue))
        if let observation = parts.observation {
            pieces.append(overdueText(observation, overdue: true))
        }
        if let meeting = parts.meeting {
            pieces.append(overdueText(meeting, overdue: true))
        }
        let separator = Text(" · ").foregroundStyle(.tertiary)
        return pieces.dropFirst().reduce(pieces[0]) { line, piece in Text("\(line)\(separator)\(piece)") }
    }

    private func overdueText(_ text: String, overdue: Bool) -> Text {
        guard overdue else { return Text(text).foregroundStyle(.secondary) }
        // A word joiner and a no-break space keep the mark on the same line as its words.
        return Text("\(Image(systemName: "exclamationmark.triangle.fill"))\u{2060}\u{00A0}\(text)")
            .foregroundStyle(RosterStyle.overdue)
            .fontWeight(.semibold)
    }

    /// The labeled value of the active sort, when it sorts by one.
    private var sortAccessory: String? {
        switch sortOrder {
        case .age:
            guard let birthday = student.birthday else { return nil }
            return "Age \(AgeUtils.quarterGlyphAgeString(for: birthday))"
        case .birthday:
            guard student.birthday != nil else { return nil }
            let next = RosterBirthday.nextOccurrence(of: student.birthday, using: calendar)
            return DateFormatters.shortMonthDay.string(from: next)
        case .alphabetical, .manual:
            return nil
        }
    }

    private var accessibilityDescription: String {
        var parts = [student.fullName, student.levelAndYearShort(on: now, calendar: calendar)]
        parts.append(contentsOf: birthdays)
        if let signals {
            parts.append(RosterSignalText.todaySpoken(signals.presence))
            parts.append(RosterSignalText.lastLessonSpoken(
                signals.lastLesson, overdue: signals.isLessonOverdue, now: now, calendar: calendar
            ))
            parts.append(RosterSignalText.upNextSpoken(signals.nextLesson, now: now, calendar: calendar))
            parts.append(RosterSignalText.observedSpoken(
                signals.lastObserved, overdue: signals.isObservationOverdue(now: now, calendar: calendar),
                now: now, calendar: calendar
            ))
            parts.append(RosterSignalText.workSpoken(signals.openWorkCount))
            if let meeting = signals.meeting { parts.append(MeetingRhythmText.spoken(meeting)) }
        } else {
            parts.append(student.isTransferred ? "transferred" : "withdrawn")
        }
        if let sortAccessory { parts.append(sortAccessory) }
        return parts.joined(separator: ", ")
    }
}

/// A child's quick actions, the same from the Mac table and the list rows.
struct StudentRowMenu: View {
    let student: CDStudent
    var onAddObservation: (() -> Void)?
    var onGiveLesson: (() -> Void)?

    var body: some View {
        if let onAddObservation {
            Button("Add Observation", systemImage: "square.and.pencil", action: onAddObservation)
        }
        if let onGiveLesson {
            Button("Give Lesson…", systemImage: "book", action: onGiveLesson)
        }
        if onAddObservation != nil || onGiveLesson != nil {
            Divider()
        }
        #if os(macOS)
        Button("Open in New Window", systemImage: "uiwindow.split.2x1") {
            if let id = student.id { openStudentInNewWindow(id) }
        }
        #endif
        Button("Copy Name", systemImage: "doc.on.doc") {
            Pasteboard.copy(student.fullName)
        }
    }
}

// The `#Preview` closure is expanded and type-checked in every compiler job
// for the module; a private view is checked once, in this file's job.
private struct StudentListRowPreview: View {
    var body: some View {
        let stack = CoreDataStack.preview
        let ctx = stack.viewContext
        let student = CDStudent(context: ctx)
        student.firstName = "John"
        student.lastName = "Doe"
        student.birthday = Date()
        student.level = .upper

        return List {
            StudentListRow(
                student: student, sortOrder: .alphabetical,
                signals: StudentSignals(
                    presence: .here,
                    lastLesson: .init(name: "Clauses", area: "Language", date: Date(), schoolDays: 0),
                    lastObserved: Date()
                )
            )
            StudentListRow(
                student: student, sortOrder: .age,
                signals: StudentSignals(presence: .absent, lastLesson: nil, lastObserved: nil)
            )
        }
        .previewEnvironment(using: stack)
    }
}

#Preview {
    StudentListRowPreview()
}
