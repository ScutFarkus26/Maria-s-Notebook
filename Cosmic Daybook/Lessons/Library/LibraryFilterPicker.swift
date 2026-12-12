// LibraryFilterPicker.swift
// Cosmic Daybook
//
// The library's filter over the middle column (plan "Lessons view A +
// Albums fold"): one segmented control, All / Not given / Given / No pages.
// It replaced the Has pages / No pages yet / Planned chips.

import SwiftUI

struct LibraryFilterPicker: View {
    @Binding var chip: LibraryChip?

    var body: some View {
        Picker("Show", selection: $chip) {
            Text("All").tag(LibraryChip?.none)
            ForEach(LibraryChip.allCases) { option in
                Text(option.title).tag(Optional(option))
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

// The `#Preview` closure is expanded and type-checked in every compiler job
// for the module; a private view is checked once, in this file's job.
private struct LibraryFilterPickerPreview: View {
    @State private var chip: LibraryChip? = .notGiven

    var body: some View {
        LibraryFilterPicker(chip: $chip)
    }
}

#Preview("Library filter") {
    LibraryFilterPickerPreview()
}
