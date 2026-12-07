// TodayViewMeetingsSection.swift
// The day's scheduled meetings, in a small section of their own after the
// lessons, led by the "Due for a meeting" line (hidden when there is neither),
// dragged into whatever order the day
// needs, plus the supporting functions
// (start/clear meeting, lesson plan resolution).

import SwiftUI
import CoreData
import OSLog

extension TodayView {

    // MARK: - Meetings Section

    @ViewBuilder
    var meetingsListSection: some View {
        if TodaySectionVisibility.showsMeetings(
            count: viewModel.scheduledMeetings.count, dueCount: viewModel.meetingsDue.count
        ) {
            Section {
                if !viewModel.meetingsDue.isEmpty {
                    TodayMeetingsDueLine(children: viewModel.meetingsDue) { startDueMeeting(with: $0) }
                        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                        .moveDisabled(true)
                }
                ForEach(viewModel.scheduledMeetings) { meeting in
                    meetingRow(meeting)
                        .id(meeting.id)
                        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                }
                .onMove { source, destination in
                    viewModel.moveMeeting(from: source, to: destination)
                }
            } header: {
                sectionHeader("Meetings")
            }
        }
    }

    private func meetingRow(_ meeting: CDScheduledMeeting) -> some View {
        TodayMeetingRow(
            names: meetingStudentName(for: meeting),
            children: meetingChildren(for: meeting),
            onStart: { startMeeting(meeting, with: $0) },
            onRemove: { clearScheduledMeeting(meeting) }
        )
    }

    // MARK: - Helpers

    func meetingStudentName(for meeting: CDScheduledMeeting) -> String {
        TodayMeetingRows.names(
            for: meeting.allStudentIDs.compactMap { UUID(uuidString: $0) },
            knownStudents: viewModel.meetingStudentsByID
        )
    }

    /// The children booked into the meeting, by short name, for the pick a
    /// group booking shows. A child no longer in the notebook is left out;
    /// when nobody is left, the first one opens (the session says she's gone).
    func meetingChildren(for meeting: CDScheduledMeeting) -> [TodayMeetingRow.Child] {
        let ids = meeting.allStudentIDs.compactMap { UUID(uuidString: $0) }
        let known = ids.compactMap { id in
            viewModel.meetingStudentsByID[id].map { TodayMeetingRow.Child(id: id, name: $0.shortName) }
        }
        if known.isEmpty, let first = ids.first {
            return [TodayMeetingRow.Child(id: first, name: "")]
        }
        return known
    }

    /// Opens the meeting with one child. Completing it takes only her off a
    /// group booking (`MeetingScheduler.clearMeeting(id:completedFor:)`).
    func startMeeting(_ meeting: CDScheduledMeeting, with studentID: UUID) {
        guard let meetingID = meeting.id else { return }
        selectedMeetingStudentID = studentID
        selectedMeetingID = meetingID
    }

    /// Opens a meeting with a child due on her rhythm; no booking to clear.
    func startDueMeeting(with studentID: UUID) {
        selectedMeetingID = nil
        selectedMeetingStudentID = studentID
    }

    func clearScheduledMeeting(_ meeting: CDScheduledMeeting) {
        guard let meetingID = meeting.id else { return }
        MeetingScheduler.clearMeeting(id: meetingID, context: viewContext)
        viewModel.reload()
    }

    func lessonForPresentation(_ presentation: CDLessonAssignment) -> CDLesson? {
        viewModel.lessonsByID[presentation.resolvedLessonID]
    }

    /// Opens the lesson's pages (`LessonPlanDocument`: the starred file, the
    /// newest remade album pages, else the first PDF). Access to a bookmarked
    /// file isn't started here: `LessonPlanDocument.open(fileAt:)` holds it
    /// while the file is open (review of the 2026-10-17 fixes, a2 #7).
    func openLessonPlan(for presentation: CDLessonAssignment) {
        guard let lesson = lessonForPresentation(presentation) else { return }
        LessonPlanDocument.open(for: lesson)
    }

    /// Print Pages… in a lesson row's menu: the lesson's pages (the one rule,
    /// `LessonPlanDocument`) to the system print UI, when they are a PDF.
    func printLessonPages(for presentation: CDLessonAssignment) {
        guard let lesson = lessonForPresentation(presentation),
              let url = LessonPlanDocument.fileURL(for: lesson) else {
            ToastService.shared.showError(
                "Couldn't find the pages. The file may have been moved or deleted. Try again in a moment."
            )
            return
        }
        guard url.pathExtension.lowercased() == "pdf" else {
            ToastService.shared.showInfo("Only PDF pages can be printed from here. Open the pages to print them.")
            return
        }
        Task {
            if let message = await PDFPrinting.printFile(at: url, jobName: lesson.name) {
                ToastService.shared.showError(message)
            }
        }
    }
}

// MARK: - Meeting Row

/// One booking on Today. Tapping a group booking asks which child to meet
/// first, since the meeting is held with one child at a time; the others
/// keep the booking until they have met (bug hunt 2026-10-11, #27).
struct TodayMeetingRow: View {
    struct Child: Identifiable, Hashable {
        let id: UUID
        let name: String
    }

    let names: String
    let children: [Child]
    let onStart: (UUID) -> Void
    let onRemove: () -> Void

    @State private var isPickingChild = false

    var body: some View {
        ScheduledMeetingListRow(studentName: names, onTap: start)
            .contextMenu {
                Button(action: start) {
                    Label("Start Meeting", systemImage: "play.fill")
                }

                Divider()

                Button(role: .destructive, action: onRemove) {
                    Label("Remove", systemImage: "calendar.badge.minus")
                }
            }
            .confirmationDialog("Who are you meeting with?", isPresented: $isPickingChild, titleVisibility: .visible) {
                ForEach(children) { child in
                    Button(child.name) { onStart(child.id) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Meet one child at a time. The others stay booked until they have met.")
            }
    }

    private func start() {
        if children.count > 1 {
            isPickingChild = true
        } else if let only = children.first {
            onStart(only.id)
        }
    }
}

// MARK: - Due for a Meeting

/// "Due for a meeting": the children most past their meeting rhythm, each
/// with how long it has been and Start Meeting.
struct TodayMeetingsDueLine: View {
    let children: [TodayMeetingsDue.Child]
    let onStart: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text("Due for a meeting")
            } icon: {
                RosterOverdueMark()
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(RosterStyle.overdue)
            .accessibilityAddTraits(.isHeader)

            ForEach(children) { child in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(child.name)
                            .font(.body)
                        if !child.detail.isEmpty {
                            Text(child.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 8)
                    Button {
                        onStart(child.id)
                    } label: {
                        Label("Start Meeting", systemImage: "play.fill")
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityLabel("Start meeting with \(child.name)")
                }
            }
        }
        .padding(.vertical, 2)
    }
}
