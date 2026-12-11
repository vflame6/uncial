import Foundation
import UniformTypeIdentifiers

/// Rewrites local `<img src>` references to image files as `data:` URIs so previews work without file access.
/// A file that is not where the reference says is looked for by `attachments`.
///
/// A page that stays in the app carries any picture its document names: nothing on it can send the
/// picture anywhere. A page that leaves the app (File ▸ Export…, print, `uncial --export`, a Shortcuts
/// action) is handed to other people, and a document from somewhere else can name a picture of the
/// reader's own (`![](/Users/me/Desktop/scan.png)`, `../../Pictures/…`, a link in its folder to a file
/// elsewhere), at a size nobody notices. With `embedsOutsideImages` off only the document's own
/// pictures are embedded: those in its folder and in the attachments folders the search walks. The
/// others stay out, listed in `omitted`, their `src` renamed `data-outside-src` so nothing tries to load
/// them, and the reader is asked.
public struct ImageInliner: Sendable {
    public let directoryURL: URL
    public let maxBytes: Int
    public let attachments: AttachmentSearch
    /// Whether a picture from outside the document's folder and its attachments folders is embedded too.
    public let embedsOutsideImages: Bool

    private static let imageSource = try! NSRegularExpression(
        pattern: #"(<img\b[^>]*?\bsrc\s*=\s*)(?:"([^"]*)"|'([^']*)')"#,
        options: [.caseInsensitive, .dotMatchesLineSeparators]
    )
    private static let scheme = try! NSRegularExpression(pattern: #"^[a-zA-Z][a-zA-Z0-9+.\-]*:"#)
    /// What `src` is called on a picture that was left out.
    static let outsideAttribute = "data-outside-src"

    /// - Parameter baseURL: the document file (its directory is used) or a directory URL.
    public init(baseURL: URL, maxBytes: Int = 20 * 1024 * 1024, attachments: AttachmentSearch = .direct, embedsOutsideImages: Bool = true) {
        self.directoryURL = baseURL.hasDirectoryPath ? baseURL : baseURL.deletingLastPathComponent()
        self.maxBytes = maxBytes
        self.attachments = attachments
        self.embedsOutsideImages = embedsOutsideImages
    }

    public func inline(_ html: String) -> String {
        inlining(html).html
    }

    /// `html` with its local pictures embedded, and the picture files that were left out because they
    /// lie outside the document's folders (none with `embedsOutsideImages`), each once, in the order
    /// the page names them, by the path the file system has for them.
    public func inlining(_ html: String) -> (html: String, omitted: [URL]) {
        let source = html as NSString
        let matches = Self.imageSource.matches(in: html, range: NSRange(location: 0, length: source.length))
        // A page without pictures asks nothing of the file system.
        guard !matches.isEmpty else { return (html, []) }
        let folders = ownFolders()
        var output = ""
        var cursor = 0
        var omitted: [URL] = []
        for match in matches {
            output += source.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            cursor = match.range.location + match.range.length
            let prefix = source.substring(with: match.range(at: 1))
            let doubleQuoted = match.range(at: 2).location != NSNotFound
            let value = source.substring(with: doubleQuoted ? match.range(at: 2) : match.range(at: 3))
            let quote = doubleQuoted ? "\"" : "'"
            guard let image = imageFile(for: value, own: folders) else {
                output += source.substring(with: match.range)
                continue
            }
            guard embedsOutsideImages || image.isOwn else {
                if !omitted.contains(image.url) { omitted.append(image.url) }
                output += Self.withholding(prefix) + quote + value + quote
                continue
            }
            if let data = try? Data(contentsOf: image.url) {
                output += prefix + quote + "data:\(image.mime);base64,\(data.base64EncodedString())" + quote
            } else {
                output += source.substring(with: match.range)
            }
        }
        output += source.substring(from: cursor)
        return (output, omitted)
    }

    /// The picture files `html` names that lie outside the document's folders: what a page that leaves
    /// the app carries only when its reader says so. Nothing is read but the files' places and sizes.
    public func outsideImages(in html: String) -> [URL] {
        let source = html as NSString
        let matches = Self.imageSource.matches(in: html, range: NSRange(location: 0, length: source.length))
        guard !matches.isEmpty else { return [] }
        let folders = ownFolders()
        var outside: [URL] = []
        for match in matches {
            let value = source.substring(with: match.range(at: 2).location != NSNotFound ? match.range(at: 2) : match.range(at: 3))
            guard let image = imageFile(for: value, own: folders), !image.isOwn, !outside.contains(image.url) else { continue }
            outside.append(image.url)
        }
        return outside
    }

    /// The picture file `source` stands for, when a page can carry it: found where the reference
    /// points or through `attachments`, an image by the name the reference gives it, `maxBytes` at
    /// most. The file is the one the file system has behind any symbolic link (`FileLocation`), and
    /// `isOwn` says whether that lies in one of `folders`, the document's own. A file from outside
    /// them must be a picture by its own name as well: a link called `photo.png` to a file elsewhere
    /// that is none (a key, a note) is no picture, in a window or in an export, asked about or not.
    func imageFile(for source: String, own folders: [[String]]) -> (url: URL, mime: String, isOwn: Bool)? {
        guard let direct = localFileURL(for: source),
              let found = attachments.locate(direct, from: directoryURL),
              let mime = Self.imageType(of: found) else { return nil }
        let fileURL = URL(fileURLWithPath: "/" + FileLocation.components(of: found).joined(separator: "/"))
        guard let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= maxBytes else { return nil }
        let isOwn = Self.isOwn(fileURL, in: folders)
        guard isOwn || Self.imageType(of: fileURL) != nil else { return nil }
        return (fileURL, mime, isOwn)
    }

    /// The image MIME type `file`'s name stands for, nil when it names no image.
    static func imageType(of file: URL) -> String? {
        guard let mime = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType, mime.hasPrefix("image/") else { return nil }
        return mime
    }

    /// The folders whose pictures are the document's own, by the names the file system has for them:
    /// the document's folder, and the attachments folder next to it and to every folder the search
    /// walks above it. The folders above themselves are not among them: with the walk up to the home
    /// folder, every picture the reader has would be the document's own.
    func ownFolders() -> [[String]] {
        var folders = [FileLocation.components(of: directoryURL)]
        guard !attachments.directoryName.isEmpty else { return folders }
        for base in attachments.directories(from: directoryURL) {
            let folder = FileLocation.components(of: URL(fileURLWithPath: attachments.directoryName, relativeTo: base))
            if !folders.contains(folder) { folders.append(folder) }
        }
        return folders
    }

    /// Whether `file` (as the file system has it) lies in one of `folders`.
    static func isOwn(_ file: URL, in folders: [[String]]) -> Bool {
        let target = FileLocation.lexicalComponents(of: file.path)
        return folders.contains { FileLocation.isInside(target, folder: $0) }
    }

    /// `prefix` (`<img … src=`) with its `src` renamed, so the page does not ask for the file.
    static func withholding(_ prefix: String) -> String {
        guard let name = prefix.range(of: "src", options: [.caseInsensitive, .backwards]) else { return prefix }
        return prefix.replacingCharacters(in: name, with: outsideAttribute)
    }

    func localFileURL(for source: String) -> URL? {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#"), !trimmed.hasPrefix("//") else { return nil }
        let range = NSRange(location: 0, length: (trimmed as NSString).length)
        if Self.scheme.firstMatch(in: trimmed, range: range) != nil {
            guard trimmed.lowercased().hasPrefix("file:"), let url = URL(string: trimmed), url.isFileURL else { return nil }
            return URL(fileURLWithPath: url.path)
        }
        let allowed = CharacterSet.urlPathAllowed.union(CharacterSet(charactersIn: "%?#"))
        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: allowed) ?? trimmed
        guard let resolved = URL(string: encoded, relativeTo: directoryURL) else { return nil }
        return URL(fileURLWithPath: resolved.path)
    }
}
