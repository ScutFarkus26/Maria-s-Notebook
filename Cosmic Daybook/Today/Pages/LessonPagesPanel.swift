// LessonPagesPanel.swift
// A lesson's pages beside the day (plan "Lesson pages beside Today", A): in
// Today's side panel on the iPad and the Mac, the same inspector the album
// page uses, so the list and the row's Given stay in view. Full screen goes
// on to the teaching view (`LessonTeachingView`).

import SwiftUI

struct LessonPagesPanel: View {
    /// Nil when the lesson has left today (bumped, or deleted).
    let item: LessonPagesItem?
    let onFullScreen: () -> Void
    let onClose: () -> Void

    @State private var file = LessonPagesFile()

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if let item {
                LessonPagesBody(item: item, file: file)
            } else {
                ContentUnavailableView(
                    "Not on Today",
                    systemImage: "calendar.badge.minus",
                    description: Text("This lesson isn't on today's list any more.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item?.lessonName ?? "Lesson Pages")
                        .font(AppTheme.ScaledFont.bodySemibold)
                        .lineLimit(2)
                    if let pages = item?.pages {
                        Text(LessonPagesText.subtitle(
                            fileTitle: pages.title,
                            page: file.currentPage + 1,
                            of: file.pageCount
                        ))
                        .font(AppTheme.ScaledFont.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Button("Close", action: onClose)
                    .controlSize(.small)
            }
            if let item {
                HStack(spacing: 8) {
                    LessonPagesFileButtons(item: item, file: file)
                    Spacer(minLength: 0)
                    Button(action: onFullScreen) {
                        Label("Full Screen", systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                    .help("Shows the pages full screen, with Finish and the next lesson")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}
