// GardenTheme.swift
// The Garden look (slim sidebar, 2026-12-12): warm paper behind every page, a
// darker paper sidebar, white cards, brown-black ink, a terracotta accent,
// SF Pro Rounded on the system text styles (no fixed sizes), pill-shaped
// buttons, and one tint per subject. The accent is the asset catalog's
// AccentColor; the rest live here so every screen reads the same values.

import SwiftUI

enum Garden {
    /// The page behind everything: #FBF6EC, dark #1C1915.
    static let paper = Color(light: rgb(0xFBF6EC), dark: rgb(0x1C1915))
    /// The sidebar: #F3EBDB, dark #24201B.
    static let sidebar = Color(light: rgb(0xF3EBDB), dark: rgb(0x24201B))
    /// Cards: white, dark #2D2823.
    static let card = Color(light: .white, dark: rgb(0x2D2823))
    /// Text: #2B2620, dark #F5EDE0.
    static let ink = Color(light: rgb(0x2B2620), dark: rgb(0xF5EDE0))
    /// The accent: #C9562C, dark #D9693A (also the AccentColor asset): dark
    /// enough that white text on a prominent button stays readable.
    static let accent = Color(light: rgb(0xC9562C), dark: rgb(0xD9693A))
    /// The sidebar's selected row (sidebar style A, 2026-12-13): the accent at
    /// 15% over the sidebar paper, worked out ahead so it stays opaque.
    /// #EDD5C1, dark #3F2B20.
    static let sidebarSelection = Color(light: rgb(0xEDD5C1), dark: rgb(0x3F2B20))
    /// The accent for small text on the sidebar paper (Coming up's days):
    /// #A8451F, dark the accent. The accent itself is 3.7:1 on the light
    /// sidebar; this is 5:1, and the dark accent is 4.6:1 on the dark one.
    static let sidebarAccentText = Color(light: rgb(0xA8451F), dark: rgb(0xD9693A))

    /// One tint per subject, light and dark.
    enum Subject {
        static let math = Color(light: rgb(0xC98606), dark: rgb(0xF0B33A))
        static let geometry = Color(light: rgb(0x23927F), dark: rgb(0x4CC3AE))
        static let language = Color(light: rgb(0xD9483F), dark: rgb(0xF07A70))
        static let geography = Color(light: rgb(0x3478C6), dark: rgb(0x6AA8EE))
        static let biology = Color(light: rgb(0x4E9741), dark: rgb(0x7CC46C))
        static let history = Color(light: rgb(0x8460C2), dark: rgb(0xB08FEA))

        /// The subject's tint for an area name, or nil for an area with none.
        static func tint(forArea area: String) -> Color? {
            switch area.normalizedForComparison() {
            case "math", "mathematics": math
            case "geometry": geometry
            case "language", "language arts": language
            case "geography": geography
            case "biology", "botany", "zoology": biology
            case "history": history
            default: nil
            }
        }
    }

    private static func rgb(_ hex: UInt32) -> Color {
        Color(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

extension View {
    /// The Garden look for a whole window: rounded type, pill buttons, the
    /// accent. Ink is not forced on the window: a fixed color would keep
    /// selected rows' text from turning white.
    func gardenLook() -> some View {
        self
            .fontDesign(.rounded)
            .buttonBorderShape(.capsule)
            .tint(Garden.accent)
    }

    /// Warm paper behind a page, showing through its lists and forms.
    func gardenPage() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(Garden.paper)
    }
}
