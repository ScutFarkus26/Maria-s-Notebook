// StudentMeetingsTab+Summary.swift
// The one-line summary on each meeting in the history: the first field the
// guide filled in, shortened.

import SwiftUI

extension StudentMeetingsTab {

    func summaryText(for meeting: CDStudentMeeting) -> String {
        let fields = [meeting.focus, meeting.reflection, meeting.requests, meeting.guideNotes]
        guard let first = fields.map({ $0.trimmed() }).first(where: { !$0.isEmpty }) else {
            return "Meeting"
        }
        return first.count > 60 ? String(first.prefix(57)) + "..." : first
    }
}
