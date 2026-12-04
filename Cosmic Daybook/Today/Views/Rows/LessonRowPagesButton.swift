// LessonRowPagesButton.swift
// A Today lesson row's pages button (plan "Library essentials", Step 1):
// "Open pages" when the lesson has pages (`LessonPlanDocument`), or "No pages
// yet" and "Album page" when it has none but is linked to an album page.

import SwiftUI

struct LessonRowPagesButton: View {
    /// The Open pages icon; nothing drawn for pages without it and `onOpen`.
    let systemImage: String?
    let title: String
    let onOpen: (() -> Void)?
    let onOpenAlbumPage: (() -> Void)?
    /// A compact row, which on an iPhone shows the icon alone.
    var isCompactRow = false

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    /// Whether the button shows its words: everywhere but a compact row on an
    /// iPhone, where it is the icon alone (spoken as its words).
    private var showsTitle: Bool {
        #if os(iOS)
        return !isCompactRow || sizeClass != .compact
        #else
        return true
        #endif
    }

    /// "No pages yet" beside Album page: not on an iPhone, where the row has
    /// no room for it (the button's hint says it).
    private var showsNoPagesNote: Bool {
        #if os(iOS)
        return sizeClass != .compact
        #else
        return true
        #endif
    }

    var body: some View {
        if let systemImage, let onOpen {
            Button(action: onOpen) {
                pill(title, systemImage: systemImage, prominent: true)
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help("Opens this lesson's pages")
            .accessibilityLabel(title)
        } else if let onOpenAlbumPage {
            HStack(spacing: 6) {
                if showsNoPagesNote {
                    Text("No pages yet")
                        .font(AppTheme.ScaledFont.caption)
                        .foregroundStyle(.orange)
                        .fixedSize()
                }
                Button(action: onOpenAlbumPage) {
                    pill("Album page", systemImage: "books.vertical", prominent: false)
                }
                .buttonStyle(.plain)
                .fixedSize()
                .help("Opens the album at this lesson's page, beside Today")
                .accessibilityLabel("Album page")
                .accessibilityHint("This lesson has no pages yet")
            }
        }
    }

    private func pill(_ words: String, systemImage: String, prominent: Bool) -> some View {
        Group {
            if showsTitle {
                Label(words, systemImage: systemImage)
                    .labelStyle(.titleAndIcon)
                    .padding(.horizontal, 10)
            } else {
                Image(systemName: systemImage)
                    .frame(width: 28)
            }
        }
        .font(AppTheme.ScaledFont.captionSemibold)
        .foregroundStyle(prominent ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        .frame(height: 28)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(prominent ? Color.accentColor.opacity(0.12)
                    : Color.secondary.opacity(UIConstants.OpacityConstants.veryFaint))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(prominent ? Color.accentColor.opacity(0.3) : Color.secondary.opacity(0.3))
        )
        // A 44-point tap area around the 28-point pill.
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }
}
