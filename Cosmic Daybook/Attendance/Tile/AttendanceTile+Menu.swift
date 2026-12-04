#if os(iOS)
import SwiftUI

// MARK: - Menu and accessibility

extension AttendanceTile {

    /// Every status, Absent with its reasons, clearing, the note and the
    /// pickup time (`AttendanceStatusMenu`), when the day can be marked. On
    /// a locked day, the mark itself (time, reason, who) and that the day is
    /// locked, with the note above as always, but nothing to change.
    @ViewBuilder
    var menu: some View {
        if !canMark {
            Section {
                Label(Self.lockedLine, systemImage: "lock.fill")
            } header: {
                Text(Self.readOnlyHeader(for: row, markedBy: markedBy))
            }
        } else {
            AttendanceStatusMenu(
                status: row.status,
                absenceReason: row.absenceReason,
                hasNote: !row.note.isEmpty,
                header: menuHeader,
                statuses: menuStatuses,
                willMark: { marked($0) },
                onSetStatus: onSetStatus,
                onMarkAbsent: onMarkAbsent,
                onNote: onNote,
                onPickup: onPickup,
                leavesAt: row.leavesAt,
                onBack: onBack
            )
        }
    }

    /// "Birthday · Back after 4 days · Present at 8:02 · by you", leaving out
    /// what isn't so.
    var menuHeader: String? {
        AttendanceStatusMenu.header(for: row, markedBy: markedBy)
    }

    static let lockedLine = "This day is locked"

    /// A locked day's menu header: the mark's header, or that there's no
    /// mark, so the menu always says something.
    static func readOnlyHeader(for row: AttendanceRow, markedBy: String?) -> String {
        AttendanceStatusMenu.header(for: row, markedBy: markedBy) ?? "Not marked"
    }

    // MARK: - Accessibility

    /// "Maya Stone, birthday, back after 4 days, Present at 8:04, out
    /// 11:15–12:40, leaves 1:30".
    var accessibilityName: String {
        let birthday = row.birthday.map { ", \($0.title.lowercased())" } ?? ""
        let away = row.daysAway.map { ", " + AttendanceRules.welcomeBackPhrase(daysAway: $0).lowercased() } ?? ""
        let trip = tripText.map { ", \($0)" } ?? ""
        let pickup = AttendanceRules.pickupText(row).map { ", \($0)" } ?? ""
        return "\(row.name)\(birthday)\(away), \(markSummary ?? row.status.displayName)\(trip)\(pickup)"
    }

    /// "Present at 8:04", "Left Early 8:02 → 1:15", "Absent, Sick", or nil
    /// while unmarked.
    var markSummary: String? { AttendanceRules.markSummary(row) }

    var voiceOverHint: String {
        Self.voiceOverHint(tapTarget: tapTarget, reason: spokenTapHint ?? tapHint)
    }

    /// What VoiceOver says a double tap does, or, when it does nothing here,
    /// why (`reason`, with one closing period however it was written) and
    /// that holding changes the mark.
    static func voiceOverHint(tapTarget: AttendanceStatus?, reason: String) -> String {
        switch tapTarget {
        case .present: return "Double tap to mark \(AttendanceStatus.present.displayName.lowercased())"
        case .tardy: return "Double tap to mark late"
        case .absent: return "Double tap to mark absent again"
        case .unmarked: return "Double tap to clear the mark"
        default:
            var sentence = reason.trimmingCharacters(in: .whitespaces)
            while sentence.hasSuffix(".") { sentence.removeLast() }
            return "\(sentence). Touch and hold to change the mark"
        }
    }
}
#endif
