// LessonPageHeader.swift
// The top of a lesson's page (plan "Lessons view A + Albums fold"): the
// name, a quiet nickname field, one line saying whether it has been given
// and whether it is on Up next, with Give…, then "Read first: <note>" when
// the strand opens with notes. The ‹ › steps through the strand are in the
// window's toolbar (`LessonDetailView`). A note for you (board 7) reads
// "NOTE FOR YOU", its path, and the lessons it comes before; it has no Give
// and no counts. Plain views, so a picture can draw them.

import CoreData
import SwiftUI

struct LessonPageHeader: View {
    let lesson: CDLesson
    let standing: LibraryModel.Standing?
    var onOpen: ((CDLesson) -> Void)?
    var onGive: ((CDLesson) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.compact) {
            if lesson.isTeacherNote {
                noteLine
            }
            Text(LibraryLessonRow.name(lesson))
                .font(AppTheme.ScaledFont.titleXLarge)
                .fontWeight(.bold)
                .fixedSize(horizontal: false, vertical: true)
            if !lesson.isTeacherNote {
                LessonNicknameField(lesson: lesson)
                LessonMaterialsField(lesson: lesson)
            }
            if lesson.isTeacherNote {
                Text(noteReadBefore)
                    .font(AppTheme.ScaledFont.callout)
                    .foregroundStyle(.secondary)
            } else {
                if standing != nil || onGive != nil { standingCard }
                if let notes = standing?.readFirst, !notes.isEmpty { readFirst(notes) }
            }
        }
    }

    // MARK: - Who it is for

    private var standingCard: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                standingText
                Spacer(minLength: 8)
                giveButton
            }
            VStack(alignment: .leading, spacing: 8) {
                standingText
                giveButton
            }
        }
    }

    private var standingText: some View {
        Text(standingLine)
            .font(AppTheme.ScaledFont.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    // "Add to Up next" is left out: Up next is worked out from each child's
    // place in the strand, and there is no action that puts one lesson on it.
    @ViewBuilder
    private var giveButton: some View {
        if let onGive, lesson.isGivable {
            Button("Give…") { onGive(lesson) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .help(standing?.nextFor.isEmpty == false
                      ? "Open the lesson for the children it is next for"
                      : "Choose children and plan this lesson")
        }
    }

    /// "Not given yet · not on Up next", or "Had by 4 · on Up next for Ari and Lena, Thursday".
    var standingLine: String {
        let hadCount = standing?.had.count ?? 0
        let given = hadCount == 0 ? "Not given yet" : "Had by \(hadCount)"
        guard let names = standing?.nextFor, !names.isEmpty else { return given + " · not on Up next" }
        var next = "on Up next for " + ListFormatter.localizedString(byJoining: names)
        if let day = standing?.nextDay { next += ", " + Self.dayName(day) }
        return given + " · " + next
    }

    /// "today", "tomorrow" or the weekday.
    static func dayName(_ day: Date, now: Date = Date(), calendar: Calendar = AppCalendar.shared) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "today" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(day, inSameDayAs: tomorrow) {
            return "tomorrow"
        }
        return day.formatted(.dateTime.weekday(.wide))
    }

    // MARK: - Read first

    private func readFirst(_ notes: [CDLesson]) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "note.text").foregroundStyle(.brown)
            Text("Read first:").foregroundStyle(.secondary)
            ForEach(notes, id: \.objectID) { note in
                Button(LibraryLessonRow.name(note)) { onOpen?(note) }
                    .buttonStyle(.borderless)
                    .disabled(onOpen == nil)
            }
        }
        .font(AppTheme.ScaledFont.callout)
        .lineLimit(1)
    }

    // MARK: - A note for you

    private var noteLine: some View {
        HStack(spacing: 10) {
            Text("NOTE FOR YOU")
                .font(AppTheme.ScaledFont.caption)
                .fontWeight(.semibold)
                .tracking(0.4)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.brown.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                .foregroundStyle(.brown)
            Text("\(lesson.area) › \(LibraryModel.strandTitle(lesson.sequence))")
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            if lesson.albumLink != nil {
                ShowInAlbumButton(lesson: lesson, title: albumButtonTitle)
                    .controlSize(.small)
                    .buttonStyle(.bordered)
            }
        }
    }

    /// "Open album p. 41".
    private var albumButtonTitle: String {
        lesson.albumLink.map { "Open album p. \($0.pageIndex + 1)" } ?? "Open album page"
    }

    /// Where the note sits: the lessons it opens, never a child's record.
    private var noteReadBefore: String {
        let strand = lesson.sequence.trimmed()
        let place = strand.isEmpty || LibraryModel.isIntroductionStrand(strand)
            ? "the lessons in \(lesson.area)" : "the lessons in \(strand)"
        return "Read before \(place). A note for you: it is never part of a child's record."
    }
}
