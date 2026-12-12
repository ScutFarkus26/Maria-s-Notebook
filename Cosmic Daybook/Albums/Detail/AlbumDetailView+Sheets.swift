import SwiftUI

// MARK: - Sheet Types & Content

#if os(iOS)
extension AlbumDetailView {

    /// The one sheet the album reader can show at a time (iPhone and iPad
    /// only). The Go to Page alert, the PDF exporter, and the toolbar
    /// popovers stay on their own state: they are different kinds of
    /// presentation, and each popover is anchored to its own toolbar item.
    enum ActiveSheet: Identifiable {
        case outline

        var id: String {
            switch self {
            case .outline: return "outline"
            }
        }
    }

    @ViewBuilder
    func sheetContent(for sheet: ActiveSheet) -> some View {
        switch sheet {
        case .outline:
            NavigationStack {
                AlbumOutlineListView(album: album, currentPage: currentPage) { node in
                    activeSheet = nil
                    goTo(pageIndex: node.pageIndex)
                }
                .navigationTitle("Contents")
                .navigationBarTitleDisplayMode(.inline)
            }
        }
    }
}
#endif
