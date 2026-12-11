import AppKit
import PDFKit

/// File ▸ Print…: prints the document's PDF, the one File ▸ Export… writes (`PDFExporter`), so paper
/// carries the same pages with their numbers. The PDF is made in a temporary folder for the paper
/// `NSPrintInfo.shared` has, PDFKit prints it through the print panel on a sheet over the document's
/// window, and the folder goes when the panel is done. A page is scaled down, never up, to what the
/// chosen paper and printer can print; another paper size picked in the panel gets the same pages,
/// smaller. Probed 2026-12-11: PDFKit's operation returns from `run()` (WebKit's never did), keeps the
/// page count and the text, and fits the page into the printer's printable area.
final class DocumentPrinter: NSObject {
    /// Where the PDFs to print are made, each in a folder of its own.
    nonisolated static let temporaryFolderPrefix = "uncial-print-"

    private var finished: CheckedContinuation<Bool, Never>?

    /// The operation that prints `document` under the job name `title`, on `printInfo`'s paper and
    /// printer. The pages bring their own margins, so the operation adds none.
    static func operation(for document: PDFDocument, title: String, printInfo: NSPrintInfo = .shared) -> NSPrintOperation? {
        let info = printInfo.copy() as! NSPrintInfo
        info.topMargin = 0
        info.bottomMargin = 0
        info.leftMargin = 0
        info.rightMargin = 0
        info.isHorizontallyCentered = true
        info.isVerticallyCentered = true
        guard let operation = document.printOperation(for: info, scalingMode: .pageScaleDownToFit, autoRotate: true) else { return nil }
        operation.jobTitle = title
        operation.printPanel.options.formUnion([.showsCopies, .showsPageRange, .showsPaperSize, .showsPreview])
        return operation
    }

    /// Renders `snapshot` to its numbered PDF and prints that: the print panel on a sheet over `window`
    /// (app-modal without one), or whatever `present` does with the operation in its place. Returns once
    /// the panel is done, printed or cancelled; the PDF is gone by then.
    func print(_ snapshot: ExportSnapshot, on window: NSWindow?,
               present: (@MainActor (NSPrintOperation, NSWindow?) async -> Bool)? = nil) async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent(Self.temporaryFolderPrefix + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let pdf = folder.appendingPathComponent(ExportFormat.pdf.fileName(for: snapshot.fileName))
        try await DocumentExporter.write(snapshot, as: .pdf, to: pdf)
        guard let document = PDFDocument(url: pdf), let operation = Self.operation(for: document, title: snapshot.title) else {
            throw ExportError.unreadablePrint
        }
        if let present {
            _ = await present(operation, window)
        } else {
            _ = await run(operation, on: window)
        }
        // The operation's view draws from the document until the job is spooled.
        withExtendedLifetime(document) {}
    }

    /// Runs `operation` on a sheet over `window`, or app-modal without one; true when it printed.
    func run(_ operation: NSPrintOperation, on window: NSWindow?) async -> Bool {
        guard let window else { return operation.run() }
        return await withCheckedContinuation { continuation in
            finished = continuation
            operation.runModal(for: window, delegate: self, didRun: #selector(printOperationDidRun(_:success:contextInfo:)), contextInfo: nil)
        }
    }

    @objc private func printOperationDidRun(_ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
        finished?.resume(returning: success)
        finished = nil
    }
}
