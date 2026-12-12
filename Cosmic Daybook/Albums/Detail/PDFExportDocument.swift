// PDFExportDocument.swift
// The file the album reader's Export Lesson hands to the system exporter.

import SwiftUI
import UniformTypeIdentifiers

final class PDFExportDocument: WritableDocument {
    static let writableContentTypes: [UTType] = [.pdf]

    let data: Data

    init(data: Data) {
        self.data = data
    }

    nonisolated func writer(configuration: sending WriteConfiguration) -> sending FileWrapperDocumentWriter<Data> {
        FileWrapperDocumentWriter(configuration) { data, _ in FileWrapper(regularFileWithContents: data) }
    }

    @MainActor func snapshot(contentType: UTType) async throws -> sending Data { data }
}
