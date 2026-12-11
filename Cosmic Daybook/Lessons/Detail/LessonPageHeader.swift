// LessonPageHeader.swift
// The top of a lesson's page (mockup board 1): "Geometry › Lines › 3 of 3"
// with ‹ › through the strand, "Before this: …", the name, and who it is
// next for with Give, then "Read first: <note>" when the strand opens with
// notes. A note for you (board 7) reads "NOTE FOR YOU", its path, and the
// lessons it comes before; it has no Give and no counts. Plain views, so a
// picture can draw them.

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
            } else if let standing {
                pathLine(standing)
            }
            Text(LibraryLessonRow.name(lesson))
                .font(AppTheme.ScaledFont.titleXLarge)
                .fontWeight(.bold)
                .fixedSize(horizontal: false, vertical: true)
            if !lesson.isTeacherNote {
                LessonNicknameLine(lesson: lesson)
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

    // MARK: - Path

    private func pathLine(_ standing: LibraryModel.Standing) -> some View {
        HStack(spacing: 8) {
            stepButton("chevron.left", to: standing.previous, label: "Previous lesson in strand")
                .keyboardShortcut("[", modifiers: .command)
            pathText(standing)
            stepButton("chevron.right", to: standing.next, label: "Next lesson in strand")
                .keyboardShortcut("]", modifiers: .command)
            Spacer(minLength: 8)
            if let previous = standing.previous {
                HStack(spacing: 4) {
                    Text("Before this:").foregroundStyle(.secondary)
                    Button(LibraryLessonRow.name(previous)) { onOpen?(previous) }
                        .buttonStyle(.borderless)
                        .disabled(onOpen == nil)
                }
                .lineLimit(1)
            }
        }
        .font(AppTheme.ScaledFont.caption)
    }

    /// "Geometry › Lines › 3 of 3", the place in bold.
    private func pathText(_ standing: LibraryModel.Standing) -> Text {
        let path = Text(standing.path).foregroundStyle(.secondary)
        guard let place = standing.place else { return path }
        return Text("\(path)\(Text(" › ").foregroundStyle(.secondary))\(Text(place).fontWeight(.semibold))")
    }

    private func stepButton(_ systemImage: String, to lesson: CDLesson?, label: String) -> some View {
        Button {
            if let lesson { onOpen?(lesson) }
        } label: {
            Image(systemName: systemImage)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(lesson == nil || onOpen == nil)
        .accessibilityLabel(label)
        .help(label)
    }

    // MARK: - Who it is for

    private var standingCard: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Text(nextLine).fontWeight(.semibold))\(Text(dayLine).foregroundStyle(.secondary))")
                    .font(AppTheme.ScaledFont.body)
                if let standing {
                    Text("Had it: \(standing.had.count) · Not yet ready: \(standing.notYetCount)")
                        .font(AppTheme.ScaledFont.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if let onGive, lesson.isGivable {
                Button(standing?.nextFor.isEmpty == false ? "Give now" : "Give…") { onGive(lesson) }
                    .buttonStyle(.bordered)
                    .help(standing?.nextFor.isEmpty == false
                          ? "Open the lesson for the children it is next for"
                          : "Choose children and plan this lesson")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.12)))
    }

    /// "Next for Ari, Lena, Tova", or plainly that Up next hasn't it this week.
    private var nextLine: String {
        guard let names = standing?.nextFor, !names.isEmpty else { return "Not on Up next this week" }
        return "Next for " + ListFormatter.localizedString(byJoining: names)
    }

    /// " · on Thursday's line".
    private var dayLine: String {
        guard let day = standing?.nextDay, standing?.nextFor.isEmpty == false else { return "" }
        return " · on \(Self.dayName(day))'s line"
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
