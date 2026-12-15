// LessonPagesFill.swift
// Pages fill the screen (Danny, 2026-12-14, from the iPad mini): on a
// lesson's page the name, nickname, "Had by" line and Give took nearly half
// the screen above the remade pages. Reading the pages down from the top
// folds that header into one line (the name and Give) so the pages fill the
// pane; reading back up to the top of the first page brings it back. The
// pages bar's Fill Screen button does the same by hand, for the Original
// album too, which never folds by itself (it opens partway into the album).
//
// The PDF viewer reports scrolling through `\.pagesScroll`; only a lesson's
// remade pages set it, so other readers of `AlbumPDFViewer` are unchanged.

import SwiftUI

/// When the pages count as read down from the top: past `foldAfter` points,
/// and back at the top only under `unfoldBefore`, so a page resting near the
/// top doesn't flick the header in and out.
enum PagesScrollFold {
    static let foldAfter: CGFloat = 48
    static let unfoldBefore: CGFloat = 6

    static func isScrolledDown(offset: CGFloat, wasScrolledDown: Bool) -> Bool {
        wasScrolledDown ? offset > unfoldBefore : offset > foldAfter
    }
}

/// Told when the pages are read down from the top (true) and back to it (false).
@MainActor
final class PagesScrollAction {
    let action: (Bool) -> Void
    init(_ action: @escaping (Bool) -> Void) { self.action = action }
    func callAsFunction(_ scrolledDown: Bool) { action(scrolledDown) }
}

extension EnvironmentValues {
    @Entry var pagesScroll: PagesScrollAction?
}

/// The header folded to one line while the pages fill the screen: the
/// lesson's name and Give.
struct LessonPagesFoldedHeader: View {
    let lesson: CDLesson
    var onGive: ((CDLesson) -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            Text(LibraryLessonRow.name(lesson))
                .font(AppTheme.ScaledFont.titleSmall)
                .fontWeight(.semibold)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            if let onGive, lesson.isGivable {
                Button("Give…") { onGive(lesson) }
                    .buttonStyle(.borderedProminent)
                    .help("Open the lesson for the children it is next for")
            }
        }
        .frame(minHeight: 44)
    }
}

/// The pages bar's Fill Screen / Show Details button.
struct PagesFillButton: View {
    @Binding var fills: Bool

    var body: some View {
        Button(fills ? "Show Details" : "Fill Screen",
               systemImage: fills ? "arrow.down.right.and.arrow.up.left"
                                  : "arrow.up.left.and.arrow.down.right") {
            withAnimation(.snappy) { fills.toggle() }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.bordered)
        .help(fills ? "Show the lesson's name, who has had it and Give" : "Let the pages fill the screen")
    }
}
