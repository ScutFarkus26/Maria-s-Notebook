import SwiftUI
import UniformTypeIdentifiers
import Foundation

/// A finished backup file, handed to the system exporter. Until 2026-11 the
/// whole backup, photos and all, was read into memory first (bug hunt
/// 2026-11-02 #9); now the exporter copies it from disk. The file must stay
/// until the exporter is done.
final class BackupPackageDocument: WritableDocument {
    static var writableContentTypes: [UTType] {
        [UTType(filenameExtension: BackupFile.fileExtension) ?? .data]
    }

    private let fileURL: URL

    init(fileURL: URL) { self.fileURL = fileURL }

    nonisolated func writer(configuration: sending WriteConfiguration) -> sending FileWrapperDocumentWriter<URL> {
        // No `.immediate`: the bytes are read as the wrapper is written out.
        FileWrapperDocumentWriter(configuration) { url, _ in try FileWrapper(url: url, options: []) }
    }

    @MainActor func snapshot(contentType: UTType) async throws -> sending URL { fileURL }
}
