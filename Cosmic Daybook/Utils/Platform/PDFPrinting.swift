// PDFPrinting.swift
// Printing PDFs from anywhere in the app (plan "Library essentials", Step 1):
// one lesson's pages, or the next school day's pages joined into one job.
// The system's own print UI does the rest: the print sheet on iPhone and
// iPad (`UIPrintInteractionController`), the print panel on the Mac
// (`PDFDocument.printOperation`, run modally for the window).

import Foundation
import OSLog
import PDFKit
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

enum PDFPrinting {
    private static let logger = Logger.lessons

    /// One document holding every page of `documents`, in order. Each page is
    /// copied first: a `PDFPage` belongs to one document at a time.
    nonisolated static func combined(_ documents: [PDFDocument]) -> PDFDocument {
        let result = PDFDocument()
        for document in documents {
            for index in 0..<document.pageCount {
                guard let page = document.page(at: index)?.copy() as? PDFPage else { continue }
                result.insert(page, at: result.pageCount)
            }
        }
        return result
    }

    /// The PDF at `url`, once its bytes are on this device (an iCloud file may
    /// have to come down first), read while holding its security-scoped
    /// access. Nil when it can't be had or isn't a PDF with pages.
    static func loadDocument(at url: URL) async -> PDFDocument? {
        let needsAccess = url.startAccessingSecurityScopedResource()
        defer { if needsAccess { url.stopAccessingSecurityScopedResource() } }
        guard let local = await UbiquitousFile.ensureLocal(url),
              let document = PDFDocument(url: local), document.pageCount > 0 else {
            logger.warning("A PDF to print couldn't be opened")
            return nil
        }
        return document
    }

    /// Prints the PDF at `url` (one lesson's pages). Returns a plain sentence
    /// when it couldn't, nil when the print UI opened.
    static func printFile(at url: URL, jobName: String) async -> String? {
        guard let document = await loadDocument(at: url) else {
            return "Couldn't open the pages to print. The file may still be downloading from iCloud. "
                + "Try again in a moment."
        }
        return present(document, jobName: jobName) ? nil : "Couldn't open the print window. Try again."
    }

    /// Opens the system's print UI for `document`, once. Returns whether it
    /// opened.
    @discardableResult
    static func present(_ document: PDFDocument, jobName: String) -> Bool {
        #if os(iOS)
        guard let data = document.dataRepresentation() else { return false }
        let printInfo = UIPrintInfo(dictionary: nil)
        printInfo.jobName = jobName
        printInfo.outputType = .general
        let controller = UIPrintInteractionController.shared
        controller.printInfo = printInfo
        controller.printingItem = data
        // The iPad's print sheet is a popover that needs an anchor: mid-window,
        // as the share sheet does (`AttachmentRow.presentShareSheet`).
        if UIDevice.current.userInterfaceIdiom == .pad, let window = foregroundWindow() {
            let anchor = CGRect(x: window.bounds.midX, y: window.bounds.midY, width: 1, height: 1)
            return controller.present(from: anchor, in: window, animated: true, completionHandler: nil)
        }
        return controller.present(animated: true, completionHandler: nil)
        #elseif os(macOS)
        guard let operation = document.printOperation(
            for: NSPrintInfo.shared, scalingMode: .pageScaleDownToFit, autoRotate: true
        ) else { return false }
        operation.jobTitle = jobName
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        } else {
            operation.run()
        }
        return true
        #else
        return false
        #endif
    }

    #if os(iOS)
    /// The key window of the scene in front.
    private static func foregroundWindow() -> UIWindow? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        return scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first
    }
    #endif
}
