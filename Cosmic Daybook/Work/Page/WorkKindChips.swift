// WorkKindChips.swift
// The Work page's kind chips: All / Practice / Follow-up / Reports /
// Projects / Book club (`ChildrenWorkRules.Filter`). The children's lists
// and the board show the same row, kept under one scene key
// ("WorkPage.filter"), so a chip chosen on one is chosen on the other.

import SwiftUI

struct WorkKindChips: View {
    /// The chosen chip's raw value, in the caller's scene storage.
    @Binding var filterRaw: String

    private var filter: ChildrenWorkRules.Filter {
        ChildrenWorkRules.Filter(rawValue: filterRaw) ?? .all
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ChildrenWorkRules.Filter.allCases) { chip in
                    Button {
                        filterRaw = chip.rawValue
                    } label: {
                        Text(chip.title)
                            .font(.scaled(.subheadline, mac: 14, weight: .semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                            .foregroundStyle(chip == filter ? Color.white : Color.primary)
                            .background(
                                Capsule().fill(chip == filter ? Color.accentColor : Color.primary.opacity(0.06))
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chip == filter ? .isSelected : [])
                }
            }
            .padding(.vertical, 8)
        }
    }
}
