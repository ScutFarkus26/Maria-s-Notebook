//  Color+Adaptive.swift
//  Cosmic Daybook
//
//  Builds appearance-adaptive colors so custom brand/status accents resolve
//  differently in Light vs Dark Mode — the way the system colors (.red, .orange,
//  …) already do. Use this for any semantic color that would otherwise be a
//  single fixed sRGB value and therefore look muddy on a dark background.
//
//  The dynamic-provider closure must not be main-actor isolated: iPadOS 27
//  and macOS 27 resolve colors on SwiftUI's async render thread, and an
//  isolated closure traps there (build 070 crash on a child's page). So the
//  platform colors are made up front and the provider is built in a
//  `nonisolated` function, which keeps the closure free of any actor check.

import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

extension Color {
    /// A color that resolves to `light` in the Light appearance and `dark` in the
    /// Dark appearance. Backed by the platform's dynamic color, so it also tracks
    /// the user's appearance changes at runtime.
    init(light: Color, dark: Color) {
        #if os(macOS)
        self = Color(nsColor: Self.adaptivePlatformColor(light: NSColor(light), dark: NSColor(dark)))
        #else
        self = Color(uiColor: Self.adaptivePlatformColor(light: UIColor(light), dark: UIColor(dark)))
        #endif
    }

    #if os(macOS)
    /// A dynamic NSColor whose provider is safe to call on any thread.
    nonisolated static func adaptivePlatformColor(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { @Sendable appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        }
    }
    #else
    /// A dynamic UIColor whose provider is safe to call on any thread.
    nonisolated static func adaptivePlatformColor(light: UIColor, dark: UIColor) -> UIColor {
        UIColor { @Sendable traits in
            traits.userInterfaceStyle == .dark ? dark : light
        }
    }
    #endif
}
