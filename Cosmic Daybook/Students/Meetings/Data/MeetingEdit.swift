import Foundation

/// The fields a saved meeting can be edited in: its day, whether it was
/// completed, and its four texts. One value both editors share — the app's
/// Edit Meeting form (`MeetingEditForm`) and Claude's `update_meeting_entry`
/// — so an edit is written the same way from either.
///
/// Only the record itself changes: its booking, focus items and work
/// reviews are left alone. `focus` is the meeting's snapshot of what she was
/// working toward, not her open goals.
struct MeetingEdit: Equatable {
    var date: Date
    var completed: Bool
    var reflection: String
    var focus: String
    var requests: String
    var guideNotes: String

    /// The meeting as it is now.
    init(_ meeting: CDStudentMeeting) {
        date = meeting.date ?? Date()
        completed = meeting.completed
        reflection = meeting.reflection
        focus = meeting.focus
        requests = meeting.requests
        guideNotes = meeting.guideNotes
    }

    /// A field `apply(to:)` changed, in the words a reply names it by.
    enum Field: String, CaseIterable {
        case date, completed, reflection, focus
        case requests = "lesson requests"
        case guideNotes = "guide notes"
    }

    /// Writes the edit into `meeting` (it doesn't save) and returns what
    /// changed. A date on the meeting's own day is no change, so the time
    /// it was held at stays; texts are trimmed.
    @discardableResult
    func apply(to meeting: CDStudentMeeting) -> [Field] {
        var changed: [Field] = []
        let oldDay = meeting.date.map { AppCalendar.startOfDay($0) }
        if oldDay != AppCalendar.startOfDay(date) {
            meeting.date = date
            changed.append(.date)
        }
        if meeting.completed != completed {
            meeting.completed = completed
            changed.append(.completed)
        }
        func write(_ value: String, to keyPath: ReferenceWritableKeyPath<CDStudentMeeting, String>, as field: Field) {
            let trimmed = value.trimmed()
            guard meeting[keyPath: keyPath] != trimmed else { return }
            meeting[keyPath: keyPath] = trimmed
            changed.append(field)
        }
        write(reflection, to: \.reflection, as: .reflection)
        write(focus, to: \.focus, as: .focus)
        write(requests, to: \.requests, as: .requests)
        write(guideNotes, to: \.guideNotes, as: .guideNotes)
        return changed
    }

    /// Whether `day` has come yet: a meeting is recorded once it is held, so
    /// neither editor moves one to a day still to come.
    static func isHeld(_ day: Date, now: Date = Date()) -> Bool {
        AppCalendar.startOfDay(day) <= AppCalendar.startOfDay(now)
    }
}
