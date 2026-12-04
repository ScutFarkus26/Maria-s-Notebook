// AlbumPageThumbnail.swift
// A small render of one album page, for a lesson's Album row. It lived in
// the album match sheet until that sheet was retired (plan "Library
// essentials", Step 4).

import PDFKit
import SwiftUI

/// A small render of one album page, so the guide can see what a lesson is
/// linked to without opening the album.
struct AlbumPageThumbnail: View {
    @Environment(AlbumLibrary.self) private var library
    let albumID: String
    let pageIndex: Int
    var width: CGFloat = 46

    @State private var image: PlatformImage?

    var body: some View {
        Group {
            if let image {
                #if os(macOS)
                Image(nsImage: image).resizable()
                #else
                Image(uiImage: image).resizable()
                #endif
            } else {
                Rectangle().fill(.quaternary)
            }
        }
        .aspectRatio(3.0 / 4.0, contentMode: .fit)
        .frame(width: width)
        .clipRounded(4)
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.quaternary))
        .accessibilityHidden(true)
        .task(id: "\(albumID)|\(pageIndex)") {
            guard image == nil,
                  let page = library.album(id: albumID)?.document?.page(at: pageIndex) else { return }
            let size = CGSize(width: width * 3, height: width * 4)
            image = page.thumbnail(of: size, for: .mediaBox)
        }
    }
}
