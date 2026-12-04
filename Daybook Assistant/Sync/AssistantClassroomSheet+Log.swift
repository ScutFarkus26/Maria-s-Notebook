import SwiftUI

// The way to show the guide what's happening when marks won't send: the
// app's log since it was opened, as a text file to share
// (`AssistantSendingReport`). Until 2026-10-23 a stuck morning left nothing
// to look at but the sync line. A row of the Help section since 2026-12-04.

extension AssistantClassroomSheet {
    /// Not for the sample class, whose marks go nowhere.
    @ViewBuilder
    var logRow: some View {
        if !AssistantSampleClass.isActive {
            ShareLink(
                item: AssistantSendingReport(),
                preview: SharePreview("Daybook Assistant log", image: Image(systemName: "doc.text"))
            ) {
                Label("Share the App's Log…", systemImage: "square.and.arrow.up")
            }
            .accessibilityHint("A text file of each try to send your marks, for your guide. Nothing goes on its own.")
        }
    }
}
