// LibraryLessonRow.swift
// One row of the library's middle column (mockup boards 1 and 7, and plan
// "Lessons view A + Albums fold"): a strand's numbered lesson with a small
// mark when it has no pages yet, "next for 3" in grey and "had 6" in a grey
// capsule, a note for you pinned above them with no number or count, and an
// Up next lesson with its place in its strand and its day. Plain views, so
// the list draws them and so can a picture.

import SwiftUI

/// A strand's lesson or note.
struct LibraryLessonRow: View {
    let row: LibraryModel.Row
    /// The strand is switched to Whole class for now.
    var isWholeClass = false
    @Environment(\.judaicAddOn) private var addOn

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if row.lesson.isTeacherNote {
                Image(systemName: "note.text")
                    .foregroundStyle(.brown)
                    .frame(width: 26, alignment: .leading)
            } else {
                Text(row.number.map(String.init) ?? "")
                    .font(AppTheme.ScaledFont.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 26, alignment: .leading)
            }
            Text(LibraryLessonRow.name(row.lesson))
                .foregroundStyle(row.lesson.isTeacherNote ? Color.brown : Color.primary)
                .fontWeight(row.lesson.isTeacherNote ? .semibold : .regular)
                .lineLimit(2)
            if !row.hasPages && !row.lesson.isTeacherNote {
                Image(systemName: "doc.badge.ellipsis")
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.orange)
                    .accessibilityLabel("No pages yet")
                    .help("No pages yet")
            }
            if addOn.lessonLinks { JewishLensMark(lesson: row.lesson) }
            Spacer(minLength: 8)
            if let meta = meta {
                Text(meta)
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if !row.lesson.isTeacherNote && row.hadCount > 0 {
                Text("had \(row.hadCount)")
                    .font(AppTheme.ScaledFont.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.14), in: Capsule())
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    /// "next for 3", "whole class" added for a switched strand; "had 6" is
    /// its own grey capsule beside it. Nothing for a note.
    var meta: String? {
        guard !row.lesson.isTeacherNote else { return nil }
        var parts: [String] = []
        if !row.nextFor.isEmpty { parts.append("next for \(row.nextFor.count)") }
        if isWholeClass && !parts.isEmpty { parts.append("whole class") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func name(_ lesson: CDLesson) -> String {
        lesson.name.trimmed().isEmpty ? "Untitled Lesson" : lesson.name
    }
}

/// One of the week's Up next lessons (board 1's middle column).
struct LibraryUpNextRow: View {
    let entry: LibraryModel.UpNextEntry

    /// "Lines · no pages yet".
    private var subline: String {
        "\(LibraryModel.strandTitle(entry.strandName)) · \(entry.row.hasPages ? "remade pages" : "no pages yet")"
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(entry.place ?? "")
                .font(AppTheme.ScaledFont.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 38, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(LibraryLessonRow.name(entry.row.lesson))
                    .lineLimit(2)
                Text(subline)
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(entry.row.hasPages ? Color.secondary : Color.orange)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(entry.isWhenReady ? "ready: \(entry.row.nextFor.count)" : "next for \(entry.row.nextFor.count)")
                Text(entry.day.formatted(.dateTime.weekday(.abbreviated)))
            }
            .font(AppTheme.ScaledFont.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// A section heading in the middle column: a subject, a section of a strand,
/// or "Read first · not part of any record" above a strand's notes.
struct LibraryListHeading: View {
    let title: String
    var isNotes = false

    var body: some View {
        Text(title.uppercased())
            .font(AppTheme.ScaledFont.caption)
            .fontWeight(.semibold)
            .tracking(0.4)
            .foregroundStyle(isNotes ? Color.brown : Color.secondary)
    }
}

/// The middle column's title and its count line.
struct LibraryListTitle: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(AppTheme.ScaledFont.titleSmall)
                .fontWeight(.bold)
            Text(subtitle)
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
