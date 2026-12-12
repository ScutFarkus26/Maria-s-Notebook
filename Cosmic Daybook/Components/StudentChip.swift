// StudentChip.swift
// The rounded student chip the app draws, written once.
//
// `StudentChip` is the rounded, area-tinted chip: 16 pt continuous corners,
// footnote-semibold text, 10 × 6 padding, the area color at 0.15. Before
// 2026-09-22 it was hand-rolled in PresentationCard, StudentPillsSection,
// PresentationDetailComponents and WorkCard+Compact, each with one extra:
// a "(Removed)" state, a record caption, a remove button, a leading icon.
// Those are the parameters here.

import SwiftUI

// MARK: - Rounded chip

struct StudentChip<Accessory: View>: View {
    /// What the text is drawn in.
    enum Foreground {
        /// The area colour — the chips on a presentation's detail and the
        /// participant chips on a compact work card.
        case tint
        /// The label colour, `.secondary` while `isMissing` — the read-only
        /// chips on a presentation card.
        case label
    }

    let label: String
    let tint: Color
    let isMissing: Bool
    let leadingSystemImage: String?
    let foreground: Foreground
    let onRemove: (() -> Void)?
    private let accessory: Accessory

    /// - Parameters:
    ///   - label: The child's short name, or "(Removed)".
    ///   - tint: The lesson area's colour.
    ///   - isMissing: The child no longer exists; the fill drops to the
    ///     faint label tint and, with `.label`, the text to `.secondary`.
    ///   - leadingSystemImage: A symbol drawn before the name in the chip's
    ///     own font.
    ///   - foreground: See `Foreground`.
    ///   - onRemove: Adds the `xmark.circle.fill` button after the accessory.
    ///   - accessory: Content between the name and the remove button, in
    ///     the inherited font (a `StudentRecordCaption`, for one).
    init(
        _ label: String,
        tint: Color,
        isMissing: Bool = false,
        leadingSystemImage: String? = nil,
        foreground: Foreground = .tint,
        onRemove: (() -> Void)? = nil,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.label = label
        self.tint = tint
        self.isMissing = isMissing
        self.leadingSystemImage = leadingSystemImage
        self.foreground = foreground
        self.onRemove = onRemove
        self.accessory = accessory()
    }

    private var fill: Color {
        isMissing
            ? Color.primary.opacity(UIConstants.OpacityConstants.faint)
            : tint.opacity(UIConstants.OpacityConstants.accent)
    }

    private var resolvedForeground: AnyShapeStyle {
        switch foreground {
        case .tint:
            return AnyShapeStyle(tint)
        case .label:
            return isMissing
                ? AnyShapeStyle(HierarchicalShapeStyle.secondary)
                : AnyShapeStyle(HierarchicalShapeStyle.primary)
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            if let leadingSystemImage {
                Image(systemName: leadingSystemImage)
                    .font(AppTheme.ScaledFont.captionSemibold)
            }
            Text(label)
                .font(AppTheme.ScaledFont.captionSemibold)
            accessory
            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.scaled(.caption, mac: 12, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(tint)
                .accessibilityLabel("Remove \(label)")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .foregroundStyle(resolvedForeground)
        .surface(UIConstants.CornerRadius.extraLarge, fill: fill, style: .continuous)
    }
}

extension StudentChip where Accessory == EmptyView {
    init(
        _ label: String,
        tint: Color,
        isMissing: Bool = false,
        leadingSystemImage: String? = nil,
        foreground: Foreground = .tint,
        onRemove: (() -> Void)? = nil
    ) {
        self.init(
            label,
            tint: tint,
            isMissing: isMissing,
            leadingSystemImage: leadingSystemImage,
            foreground: foreground,
            onRemove: onRemove
        ) {
            EmptyView()
        }
    }
}
