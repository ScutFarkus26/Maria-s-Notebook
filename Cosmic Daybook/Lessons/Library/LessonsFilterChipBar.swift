// LessonsFilterChipBar.swift
// Cosmic Daybook
//
// The library's chips (plan "Library essentials", Step 5): Has pages, No
// pages yet, Planned. One at a time; tapping the chip that's on turns it off.

import SwiftUI

struct LessonsFilterChipBar: View {
    @Binding var chip: LibraryChip?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            chips
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
        }
    }

    /// The chips themselves, outside the scroll view so a picture can draw them.
    var chips: some View {
        HStack(spacing: 8) {
            ForEach(LibraryChip.allCases) { option in
                FilterChip(
                    label: option.title,
                    icon: option.systemImage,
                    isActive: chip == option,
                    onTap: { chip = chip == option ? nil : option }
                )
            }
        }
    }
}

// The `#Preview` closure is expanded and type-checked in every compiler job
// for the module; a private view is checked once, in this file's job.
private struct LessonsFilterChipBarPreview: View {
    @State private var chip: LibraryChip? = .hasPages

    var body: some View {
        LessonsFilterChipBar(chip: $chip)
    }
}

#Preview("Library chips") {
    LessonsFilterChipBarPreview()
}
