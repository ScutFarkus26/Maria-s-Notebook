import SwiftUI

/// "Check first" in the Groups page's orange: ready by the record, with
/// something to look at before the lesson, which the caption or help beside
/// it says. The student picker's rows and the Inbox's lines show it.
struct CheckFirstTag: View {
    var body: some View {
        Text("Check first")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.orange)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Capsule().fill(Color.orange.opacity(0.15)))
            .accessibilityLabel("Ready, check first")
    }
}
