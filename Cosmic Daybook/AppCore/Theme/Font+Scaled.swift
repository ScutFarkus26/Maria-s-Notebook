// Font+Scaled.swift
// One font for both platforms: a text style on iPhone and iPad, so it grows
// with Dynamic Type, and a fixed point size on the Mac, where the text styles
// come out at 10–12 pt and read too small on a large display (2026-12-12).
// The only place in the app that branches a font on the platform: call sites
// say `.font(.scaled(.caption, mac: 12))` and never write their own #if.

import SwiftUI

extension Font {
    /// A text style on iOS and iPadOS, `mac` points on macOS.
    ///
    /// Leave `design` nil to keep the window's design (the Garden look sets
    /// SF Pro Rounded with `.fontDesign(.rounded)`); pass one only where the
    /// spot names its own.
    nonisolated static func scaled(
        _ style: Font.TextStyle,
        mac: CGFloat,
        weight: Font.Weight? = nil,
        design: Font.Design? = nil
    ) -> Font {
        #if os(macOS)
        .system(size: mac, weight: weight, design: design)
        #else
        .system(style, design: design, weight: weight)
        #endif
    }
}
