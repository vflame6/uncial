import AppKit
import PDFKit
import Testing
import UncialCore
@testable import Uncial

@MainActor
@Suite(.serialized) struct DocumentPrinterTests {
    private let directory = TemporaryDirectory()
    private var folder: URL { directory.url }

    private var longNote: ExportSnapshot {
        let paragraphs = (1...60).map { "Paragraph \($0) runs long enough to fill a line and a half of a printed page, so the note needs several pages." }
        return ExportSnapshot(text: "# Long note\n\n" + paragraphs.joined(separator: "\n\n"), fileURL: folder.appendingPathComponent("long.md"),
                              theme: .macOS, remoteContent: false, attachments: .direct)
    }

    /// `operation` set to write its pages to `url` instead of a printer, with no panel.
    private func saving(_ operation: NSPrintOperation, to url: URL) -> NSPrintOperation {
        operation.printInfo.jobDisposition = .save
        operation.printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        return operation
    }

    private func printFolders() -> Set<String> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)) ?? []
        return Set(names.filter { $0.hasPrefix(DocumentPrinter.temporaryFolderPrefix) })
    }

    /// What prints is the export's PDF: as many pages, each with its number, under the document's
    /// name, with no margins added to the ones the pages have. Run on a sheet's path (a window) and
    /// without a window, where PDFKit's operation returns from `run()` (WebKit's never did).
    @Test(arguments: [true, false])
    func printsTheExportsPages(onWindow: Bool) async throws {
        let exported = folder.appendingPathComponent("exported.pdf")
        try await DocumentExporter.write(longNote, as: .pdf, to: exported)
        let document = try #require(PDFDocument(url: exported))
        #expect(document.pageCount > 1)

        let operation = try #require(DocumentPrinter.operation(for: document, title: "long"))
        #expect(operation.jobTitle == "long")
        #expect(operation.printInfo.topMargin == 0 && operation.printInfo.bottomMargin == 0 && operation.printInfo.leftMargin == 0 && operation.printInfo.rightMargin == 0)
        #expect(operation.printInfo.paperSize == NSPrintInfo.shared.paperSize)
        #expect(operation.printPanel.options.contains([.showsPaperSize, .showsPageRange, .showsCopies]))
        let printed = folder.appendingPathComponent("printed.pdf")
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        #expect(await DocumentPrinter().run(saving(operation, to: printed), on: onWindow ? window : nil))

        let pages = try #require(PDFDocument(url: printed))
        #expect(pages.pageCount == document.pageCount)
        for index in 0..<pages.pageCount {
            let text = pages.page(at: index)?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            #expect(text.hasSuffix("\(index + 1)"), "page \(index + 1) ends with “\(text.suffix(30))”")
        }
        #expect(pages.string?.contains("Paragraph 60 runs long") == true)
    }

    /// Printing a document renders its PDF for the occasion, in a temporary folder, hands the print
    /// panel an operation for it, and removes the folder once the panel is done.
    @Test func printsADocumentFromATemporaryPDFThatGoesAfterwards() async throws {
        let before = printFolders()
        let printed = folder.appendingPathComponent("printed.pdf")
        var made: Set<String> = []
        try await DocumentPrinter().print(longNote, on: nil) { operation, window in
            made = self.printFolders().subtracting(before)
            return self.saving(operation, to: printed).run()
        }
        #expect(made.count == 1)
        #expect(printFolders().subtracting(before).isEmpty)
        let pages = try #require(PDFDocument(url: printed))
        #expect(pages.pageCount > 1 && pages.string?.contains("Paragraph 60 runs long") == true)
    }

    /// File ▸ Print… and Export… of a window wait for each other, and a print that fails is reported.
    @Test func printingHoldsTheMenuItemsAndReportsAFailure() async throws {
        let exporter = DocumentExporter()
        var printed: [String] = []
        var finish: CheckedContinuation<Void, Never>?
        exporter.printDocument = { snapshot, _ in
            printed.append(snapshot.title)
            await withCheckedContinuation { finish = $0 }
        }
        exporter.print(longNote, window: nil)
        #expect(exporter.isRunning)
        await eventually { finish != nil }
        // A second print, or an export, while the first is on its way does nothing.
        exporter.print(longNote, window: nil)
        let suites = PreferenceSuites()
        defer { suites.removeAll() }
        exporter.run(longNote, settings: AppSettings(defaults: suites.make(), applyAppearance: false), window: nil)
        #expect(exporter.isRunning)
        finish?.resume()
        await eventually { !exporter.isRunning }
        #expect(!exporter.isRunning && printed == ["long"])

        var reported: Error?
        exporter.reportPrintError = { error, _ in reported = error }
        exporter.printDocument = { _, _ in throw ExportError.printFailed }
        exporter.print(longNote, window: nil)
        await eventually { !exporter.isRunning }
        #expect(reported != nil && !exporter.isRunning)
    }

    /// An untitled document exports and prints as Untitled, and its scratch folder is not where the
    /// export panel starts.
    @Test func anUntitledDocumentPrintsAndExportsAsUntitled() throws {
        let untitled = UntitledDocuments(folder: directory.url("untitled", isDirectory: true))
        let model = DocumentViewModel(fileURL: try untitled.makeScratch(), initialText: "", starts: false, untitled: untitled)
        model.updateText("typed")
        let snapshot = ExportSnapshot(model: model)
        #expect(snapshot.isUntitled && snapshot.fileName == "Untitled.md" && snapshot.title == "Untitled" && snapshot.directory == nil)
        #expect(ExportFormat.pdf.fileName(for: snapshot.fileName) == "Untitled.pdf")
        let named = ExportSnapshot(model: DocumentViewModel(fileURL: folder.appendingPathComponent("note.md"), initialText: "saved", starts: false, untitled: untitled))
        #expect(!named.isUntitled && named.directory?.path == folder.path)
    }
}
