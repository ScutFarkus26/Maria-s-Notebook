// AlbumsSettingsView.swift
// Settings › Intelligence › Albums (plan "Lessons view A + Albums fold"):
// the album folders, moved here from the Albums section's Library Options
// menu when that section folded into Lessons. Choose a folder, take one
// away, keep every album in iCloud so the iPad has them, and read the
// albums again for search. The PDFs stay where they live
// (`docs/Technical notes/ALBUMS.md`).

import SwiftUI
import UniformTypeIdentifiers

struct AlbumsSettingsView: View {
    @State private var showsFolderPicker = false

    private var library: AlbumLibrary { AlbumLibrary.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.compact) {
            Text(statusLine)
                .font(AppTheme.ScaledFont.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ForEach(library.removableFolderURLs, id: \.path) { url in
                HStack {
                    Label(url.lastPathComponent, systemImage: "folder")
                    Spacer(minLength: 8)
                    if library.removableFolderURLs.count > 1 || library.shelfURL != nil {
                        Button("Remove", role: .destructive) { library.removeFolder(url) }
                            .buttonStyle(.borderless)
                    }
                }
                .frame(minHeight: 32)
            }

            HStack(spacing: AppTheme.Spacing.small) {
                Button(library.removableFolderURLs.isEmpty ? "Choose Albums Folder…" : "Add Albums Folder…",
                       systemImage: "folder.badge.plus") {
                    showsFolderPicker = true
                }
                Button("Keep All Albums in iCloud", systemImage: "icloud.and.arrow.up") {
                    Task { await library.keepInICloud(library.albums) }
                }
                .disabled(!library.canKeepInICloud || library.albums.isEmpty
                          || library.albums.allSatisfy { library.isKeptInICloud($0) })
                Button("Read the Albums Again", systemImage: "arrow.clockwise") { library.rebuildIndex() }
                    .disabled(library.state != .ready || library.indexing)
                    .help("Rebuild album search, if it misses pages you know are there")
            }
            .buttonStyle(.bordered)
        }
        .task { library.bootstrapIfNeeded() }
        .fileImporter(isPresented: $showsFolderPicker, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { library.chooseFolder(url) }
        }
        .alert("Couldn't Update iCloud Albums",
               isPresented: .init(get: { library.shelfError != nil },
                                  set: { if !$0 { library.shelfError = nil } })) {
            Button("OK") { library.shelfError = nil }
        } message: {
            Text(library.shelfError ?? "")
        }
    }

    /// "12 albums, 3,410 pages, ready to search", or what is happening instead.
    private var statusLine: String {
        switch library.state {
        case .needsFolder:
            return "Choose the folder that holds your album PDFs. They stay where they are; "
                + "each album opens in a lesson's Original album tab."
        case .loading:
            return "Opening the albums…"
        case .failed:
            return "Couldn't open the album folder. Choose it again."
        case .ready:
            let albums = library.albums.count == 1 ? "1 album" : "\(library.albums.count) albums"
            if library.indexing { return "\(albums). Getting search ready…" }
            return "\(albums), \(library.indexedPageCount.formatted()) pages, ready to search in Lessons."
        }
    }
}
