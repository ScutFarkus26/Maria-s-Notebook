// PresentationGroupNoteSection.swift
// "What did you notice?": one note for the group. Each child's own line
// goes in her row below.

import SwiftUI

struct PresentationGroupNoteSection: View {
    @Bindable var session: PresentationSession

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("What did you notice?")
                .font(AppTheme.ScaledFont.calloutSemibold)

            TextField(
                "Leave it blank if there's nothing to add.",
                text: $session.groupNote,
                axis: .vertical
            )
            .lineLimit(3...8)
            .textFieldStyle(.bordered)
            .textInputBorderShape(.roundedRectangle)
        }
    }
}
