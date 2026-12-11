import Foundation
import Observation
import SwiftUI

/// Where a link leads, in words for the status bar. A document is untrusted and a link's text says
/// nothing about its destination (`[your bank](https://evil.example)`), so the window shows the
/// destination while the pointer is over the link, before any click.
nonisolated enum LinkTarget {
    /// Characters that can make a path read as another one: controls, and the marks that turn the
    /// direction of the text after them.
    private static let deceptive: CharacterSet = {
        var set = CharacterSet.controlCharacters
        set.insert(charactersIn: "\u{200E}\u{200F}\u{202A}\u{202B}\u{202C}\u{202D}\u{202E}\u{2066}\u{2067}\u{2068}\u{2069}\u{061C}")
        return set
    }()

    /// `href`, a link's destination as the page resolved it (`a.href`, or the editor's resolved URL), as
    /// the status bar shows it: a place in the page itself as `#name`, a file as its path with `~` for
    /// the home folder, anything else as it is, the host in the ASCII form WebKit and Foundation give
    /// it (a look-alike name shows as `xn--…`). Nil for no link. `page` is the URL of the page that
    /// holds the link, when it has one.
    static func display(_ href: String?, page: URL? = nil, home: String = NSHomeDirectory()) -> String? {
        guard let href = href?.trimmingCharacters(in: .whitespacesAndNewlines), !href.isEmpty else { return nil }
        guard let url = URL(string: href) else { return href }
        if let fragment = url.fragment(percentEncoded: true), isPage(url, page: page) {
            return "#" + (plain(fragment.removingPercentEncoding) ?? fragment)
        }
        guard url.isFileURL else { return href }
        // A path that would not read as written stays in its encoded form.
        guard let path = plain(url.path(percentEncoded: false)) else { return href }
        let shown = path == home ? "~" : path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
        return url.fragment.map { shown + "#" + $0 } ?? shown
    }

    /// Whether `url` points into the page it stands on: the page's own URL but for the fragment, or the
    /// blank page a document without a folder is loaded as.
    private static func isPage(_ url: URL, page: URL?) -> Bool {
        func bare(_ url: URL) -> String {
            var components = URLComponents(url: url, resolvingAgainstBaseURL: true)
            components?.fragment = nil
            return components?.string ?? url.absoluteString
        }
        let target = bare(url)
        return target == "about:blank" || page.map(bare) == target
    }

    /// `text` when it holds nothing that makes it read as something else.
    private static func plain(_ text: String?) -> String? {
        guard let text, text.unicodeScalars.allSatisfy({ !deceptive.contains($0) }) else { return nil }
        return text
    }
}

/// The destination of the link under the pointer in one document window, for the status bar or, when
/// that is hidden, the bubble in the window's corner. An object of its own: only the two small views
/// that show it are drawn again when the pointer moves over a link.
@Observable
final class LinkHover {
    var target: String?
}

/// The link under the pointer, at the window's lower left corner while the status bar is hidden.
struct LinkTargetBubble: View {
    let hover: LinkHover

    var body: some View {
        if let target = hover.target {
            let shape = UnevenRoundedRectangle(topTrailingRadius: 6)
            Text(target)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(.bar, in: shape)
                .overlay(shape.strokeBorder(.separator))
                .frame(maxWidth: 560, alignment: .leading)
                .allowsHitTesting(false)
                .accessibilityLabel("Link to \(target)")
        }
    }
}
