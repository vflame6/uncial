import AppKit
import UniformTypeIdentifiers

/// What the app says about the pictures a document shows from outside its own folders before a page
/// with them leaves the app: an export lists them in its panel and asks, a print on an alert.
enum OutsideImages {
    /// What the reader decides about them.
    enum Answer {
        case include, leaveOut, cancel
    }

    /// How many there are, and in which document.
    static func message(count: Int, documentName: String) -> String {
        count == 1
            ? String(localized: "“\(documentName)” shows 1 picture from outside its folder.")
            : String(localized: "“\(documentName)” shows \(count) pictures from outside its folder.")
    }

    /// Why the reader is asked.
    static var explanation: String {
        String(localized: "A document can name any picture on this Mac. These are neither in the document’s folder nor in its attachments folders, so they stay out unless you include them.")
    }

    /// The files one to a line, `~` for the home folder, the first `limit` and then how many more.
    static func listing(_ images: [URL], limit: Int = 6, home: String = NSHomeDirectory()) -> String {
        var lines = images.prefix(limit).map { GeneralSettingsView.displayPath($0.path, home: home) }
        if images.count > limit {
            lines.append(String(localized: "and \(images.count - limit) more"))
        }
        return lines.joined(separator: "\n")
    }

    /// Asks before a print: a sheet over `window`, or app-modal without one. Leaving them out is the
    /// default button.
    static func ask(about images: [URL], in documentName: String, on window: NSWindow?) async -> Answer {
        let alert = NSAlert()
        alert.messageText = message(count: images.count, documentName: documentName)
        alert.informativeText = listing(images) + "\n\n" + explanation
        alert.addButton(withTitle: String(localized: "Leave Out"))
        alert.addButton(withTitle: String(localized: "Include"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        let response: NSApplication.ModalResponse
        if let window, window.isVisible, window.attachedSheet == nil {
            response = await alert.beginSheetModal(for: window)
        } else {
            response = alert.runModal()
        }
        switch response {
        case .alertFirstButtonReturn: return .leaveOut
        case .alertSecondButtonReturn: return .include
        default: return .cancel
        }
    }
}

/// The save panel of File ▸ Export…: a Format popup (PDF, HTML) under the name switches the name's
/// extension and the one type the panel allows. It opens in the document's folder, named after it.
/// When the document shows pictures from outside its own folders, the panel lists them under the popup
/// with a box to include them, unchecked.
final class ExportPanel: NSObject {
    /// What the reader chose in the panel.
    struct Choice {
        let url: URL
        let format: ExportFormat
        /// Whether the pictures from outside the document's folders go into the export.
        let includesOutsideImages: Bool
    }

    let panel = NSSavePanel()
    private(set) var format: ExportFormat
    private let popup = NSPopUpButton(frame: .zero, pullsDown: false)
    /// The box that lets the listed pictures into the export; there only when there are any.
    let includeOutsideImages: NSButton?
    /// The width the texts about outside pictures wrap at.
    private static let accessoryWidth: CGFloat = 420

    init(format: ExportFormat, documentName: String, directory: URL?, outsideImages: [URL] = []) {
        self.format = format
        includeOutsideImages = outsideImages.isEmpty ? nil
            : NSButton(checkboxWithTitle: outsideImages.count == 1 ? String(localized: "Include this picture") : String(localized: "Include these pictures"),
                       target: nil, action: nil)
        super.init()
        panel.title = String(localized: "Export")
        panel.prompt = String(localized: "Export")
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        if let directory {
            panel.directoryURL = directory
        }
        panel.nameFieldStringValue = documentName
        popup.addItems(withTitles: ExportFormat.allCases.map(\.title))
        popup.target = self
        popup.action = #selector(formatChosen(_:))
        let row = NSStackView(views: [NSTextField(labelWithString: "Format:"), popup])
        if let includeOutsideImages {
            let message = NSTextField(wrappingLabelWithString: OutsideImages.message(count: outsideImages.count, documentName: documentName)
                + " " + OutsideImages.explanation)
            let list = NSTextField(wrappingLabelWithString: OutsideImages.listing(outsideImages))
            list.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            list.textColor = .secondaryLabelColor
            list.lineBreakMode = .byTruncatingMiddle
            list.maximumNumberOfLines = 0
            for label in [message, list] {
                label.preferredMaxLayoutWidth = Self.accessoryWidth
                label.widthAnchor.constraint(lessThanOrEqualToConstant: Self.accessoryWidth).isActive = true
            }
            includeOutsideImages.state = .off
            let column = NSStackView(views: [row, message, list, includeOutsideImages])
            column.orientation = .vertical
            column.alignment = .leading
            column.spacing = 8
            column.edgeInsets = NSEdgeInsets(top: 12, left: 20, bottom: 12, right: 20)
            column.setFrameSize(column.fittingSize)
            panel.accessoryView = column
        } else {
            row.edgeInsets = NSEdgeInsets(top: 12, left: 20, bottom: 12, right: 20)
            row.setFrameSize(row.fittingSize)
            panel.accessoryView = row
        }
        select(format)
    }

    /// Whether the reader checked the box: never without one.
    var includesOutsideImages: Bool { includeOutsideImages?.state == .on }

    /// Shows `format` in the popup, allows only its type and gives the name its extension.
    func select(_ format: ExportFormat) {
        self.format = format
        popup.selectItem(at: ExportFormat.allCases.firstIndex(of: format) ?? 0)
        panel.allowedContentTypes = [format.contentType]
        panel.nameFieldStringValue = format.fileName(for: panel.nameFieldStringValue)
    }

    @objc private func formatChosen(_ sender: NSPopUpButton) {
        select(ExportFormat.allCases[sender.indexOfSelectedItem])
    }

    /// Shows the panel as a sheet on `window` (app-modal without one) and hands over the chosen file,
    /// format and answer about outside pictures, or nil on Cancel. The panel keeps this object alive until then.
    func begin(on window: NSWindow?, completion: @escaping (Choice?) -> Void) {
        let finish: (NSApplication.ModalResponse) -> Void = { [self] response in
            completion(response == .OK ? panel.url.map { Choice(url: $0, format: format, includesOutsideImages: includesOutsideImages) } : nil)
        }
        if let window {
            panel.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(panel.runModal())
        }
    }
}
