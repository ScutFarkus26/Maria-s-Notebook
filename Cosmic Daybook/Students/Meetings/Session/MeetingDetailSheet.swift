// MeetingDetailSheet.swift
// Full meeting detail presented as a sheet, with Edit (MeetingEditForm)

import SwiftUI
import CoreData

struct MeetingDetailSheet: View {
    @ObservedObject var meeting: CDStudentMeeting
    /// Called after an edit is saved, for a host that lists meetings from
    /// a snapshot (Today) and must read them again.
    var onSaved: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var viewContext

    @State private var isEditing: Bool

    /// `startsEditing` opens straight in the editor (a row's Edit…).
    init(meeting: CDStudentMeeting, startsEditing: Bool = false, onSaved: (() -> Void)? = nil) {
        self.meeting = meeting
        self.onSaved = onSaved
        _isEditing = State(initialValue: startsEditing)
    }

    var body: some View {
        NavigationStack {
            if isEditing {
                MeetingEditForm(meeting: meeting) { saved in
                    isEditing = false
                    if saved { onSaved?() }
                }
            } else {
                detail
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var detail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !meeting.reflection.trimmed().isEmpty {
                    DetailLine(title: "Reflection", text: meeting.reflection)
                }

                if !meeting.focus.trimmed().isEmpty {
                    DetailLine(title: "Focus", text: meeting.focus)
                }

                if !meeting.requests.trimmed().isEmpty {
                    DetailLine(title: "Requests", text: meeting.requests)
                }

                if !meeting.guideNotes.trimmed().isEmpty {
                    DetailLine(title: "Guide Notes", text: meeting.guideNotes)
                }

                // Work Reviewed section
                workReviewsSection

                // Focus Items section
                focusItemsSection

                if meeting.reflection.trimmed().isEmpty
                    && meeting.focus.trimmed().isEmpty
                    && meeting.requests.trimmed().isEmpty
                    && meeting.guideNotes.trimmed().isEmpty
                    && workReviews.isEmpty
                    && focusItems.isEmpty {
                    Text("No notes recorded")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
        }
        .navigationTitle(
            (meeting.date ?? Date()).formatted(date: .long, time: .omitted)
        )
        #if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { isEditing = true }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
    }

    // MARK: - Work Reviews

    private var workReviews: [CDMeetingWorkReview] {
        guard let meetingID = meeting.id else { return [] }
        return MeetingReviewService.fetchReviews(meetingID: meetingID, context: viewContext)
    }

    @ViewBuilder
    private var workReviewsSection: some View {
        let reviews = workReviews
        if !reviews.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label("Work Reviewed", systemImage: "tray.full")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.primary)
                    .padding(.top, 4)

                ForEach(reviews, id: \.id) { review in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(AppColors.success)
                            .padding(.top, 2)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(workTitle(for: review.workID))
                                .font(.footnote.weight(.medium))

                            if !review.noteText.trimmed().isEmpty {
                                Text(review.noteText)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }

    private func workTitle(for workID: String) -> String {
        if let work = viewContext.object(CDWorkModel.self, id: UUID(uuidString: workID) ?? UUID()) {
            let title = work.title.trimmed()
            return title.isEmpty ? "Work Item" : title
        }
        return "Work Item"
    }

    // MARK: - Focus Items

    private var focusItems: [CDStudentFocusItem] {
        guard let meetingID = meeting.id else { return [] }
        return FocusItemService.fetchForMeeting(meetingID: meetingID, context: viewContext)
    }

    @ViewBuilder
    private var focusItemsSection: some View {
        let items = focusItems
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label("Focus Items", systemImage: "target")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.primary)
                    .padding(.top, 4)

                ForEach(items, id: \.id) { item in
                    HStack(spacing: 8) {
                        if item.createdInMeetingID == meeting.id?.uuidString {
                            Text("New")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .capsuleFill(.accent)
                        }

                        if item.isResolved {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(AppColors.success)
                        } else if item.isDropped {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Text(item.text)
                            .font(.footnote)
                            .strikethrough(item.isResolved || item.isDropped)
                            .foregroundStyle(item.isResolved || item.isDropped ? .secondary : .primary)
                    }
                }
            }
        }
    }
}
