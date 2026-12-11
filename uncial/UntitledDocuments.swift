import Foundation
import UncialCore

/// Where untitled documents live until their first save. `DocumentGroup(viewing:)` cannot make an
/// untitled NSDocument (a viewer scene has no New), so File ▸ New opens a scratch file the app made:
/// `<folder>/<uuid>/Untitled.md`, empty, in the user's temporary folder. The text typed into it stays
/// in the window (`DocumentViewModel` never writes an untitled document on its own); the first save
/// asks where, writes there, and the scratch folder goes, with the window when it closes unsaved.
/// What was pasted or dropped into the document sits next to the scratch file and moves along.
nonisolated struct UntitledDocuments: Sendable {
    /// The scratch file's name, which the first save offers.
    static let fileName = "Untitled.md"
    /// What an untitled document's window, alerts, exports and prints call it.
    static var title: String { String(localized: "Untitled") }

    /// The app's own; the unit tests' host (the app itself, under its bundle id) gets a folder apart.
    static let shared = UntitledDocuments(folder: AppDelegate.isTestHost(ProcessInfo.processInfo.environment)
        ? userTemporaryDirectory().appendingPathComponent("com.maksimradaev.uncial/untitled-tests-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        : defaultFolder)

    let folder: URL

    static var defaultFolder: URL {
        userTemporaryDirectory().appendingPathComponent("com.maksimradaev.uncial/untitled", isDirectory: true)
    }

    /// The user's temporary folder as the system names it (`getconf DARWIN_USER_TEMP_DIR`), whatever
    /// `TMPDIR` says in this process.
    static func userTemporaryDirectory() -> URL {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let length = confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count)
        guard length > 0, length <= buffer.count else { return FileManager.default.temporaryDirectory }
        return URL(fileURLWithPath: String(cString: buffer), isDirectory: true)
    }

    /// Whether `url` is a scratch file (or anything else) inside the untitled folder.
    func holds(_ url: URL?) -> Bool {
        guard let url, url.isFileURL else { return false }
        return Self.canonicalPath(url).hasPrefix(Self.canonicalPath(folder) + "/")
    }

    /// A new, empty scratch file in a folder of its own.
    func makeScratch() throws -> URL {
        let home = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = home.appendingPathComponent(Self.fileName)
        try Data().write(to: file)
        return file
    }

    /// Removes the scratch file `url` with its folder: only a file directly in a folder of the untitled
    /// folder, so nothing else can go by mistake.
    func discard(_ url: URL) {
        guard let home = scratchFolder(of: url) else { return }
        try? FileManager.default.removeItem(at: home)
        // The untitled folder goes with its last scratch folder (`rmdir` leaves one that holds any).
        rmdir(folder.path)
    }

    /// The folder a scratch file has to itself, nil for any other URL.
    func scratchFolder(of url: URL) -> URL? {
        let base = Self.canonicalPath(folder)
        let path = Self.canonicalPath(url)
        guard path.hasPrefix(base + "/") else { return nil }
        let components = path.dropFirst(base.count + 1).split(separator: "/", omittingEmptySubsequences: true)
        guard components.count == 2 else { return nil }
        return folder.appendingPathComponent(String(components[0]), isDirectory: true)
    }

    /// Removes the scratch folders nothing changed for `age` seconds: what a crash or a kill left behind.
    /// A window's own scratch goes when the window closes or the app quits.
    func removeAbandoned(olderThan age: TimeInterval = 86_400, now: Date = Date()) {
        let fileManager = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isDirectoryKey]
        guard let homes = try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else { return }
        for home in homes {
            var newest = (try? home.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if let files = fileManager.enumerator(at: home, includingPropertiesForKeys: keys) {
                for case let file as URL in files {
                    newest = max(newest, (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast)
                }
            }
            if now.timeIntervalSince(newest) > age {
                try? fileManager.removeItem(at: home)
            }
        }
    }

    /// What was pasted or dropped into an untitled document: every file in `scratchFolder` but the
    /// scratch file itself, as paths relative to the folder.
    static func companions(in scratchFolder: URL) -> [String] {
        let base = canonicalPath(scratchFolder)
        guard let files = FileManager.default.enumerator(at: scratchFolder, includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
        var paths: [String] = []
        for case let file as URL in files {
            guard (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            let path = String(canonicalPath(file).dropFirst(base.count + 1))
            if path != fileName { paths.append(path) }
        }
        return paths.sorted()
    }

    /// Moves the document's companions from `scratchFolder` to the same places under `directory`, where
    /// the document was saved, so its links still reach them. A file already there with the same
    /// contents is used as it is; next to a different file of that name the companion takes a free name
    /// (`name 2.ext`). Returns the link destinations that changed for that, old → new, as
    /// `AttachmentImporter.linkDestination` writes them; throws when a file could not be moved, the
    /// others moved.
    static func moveCompanions(from scratchFolder: URL, to directory: URL) throws -> [String: String] {
        let fileManager = FileManager.default
        var renamed: [String: String] = [:]
        var failure: Error?
        for path in companions(in: scratchFolder) {
            let source = scratchFolder.appendingPathComponent(path)
            let wanted = directory.appendingPathComponent(path)
            do {
                try fileManager.createDirectory(at: wanted.deletingLastPathComponent(), withIntermediateDirectories: true)
                var target = wanted
                var counter = 2
                var isSame = false
                while fileManager.fileExists(atPath: target.path) {
                    if fileManager.contentsEqual(atPath: source.path, andPath: target.path) {
                        isSame = true
                        break
                    }
                    let name = wanted.deletingPathExtension().lastPathComponent
                    let ext = wanted.pathExtension
                    target = wanted.deletingLastPathComponent().appendingPathComponent(ext.isEmpty ? "\(name) \(counter)" : "\(name) \(counter).\(ext)")
                    counter += 1
                }
                if isSame {
                    try fileManager.removeItem(at: source)
                } else {
                    try fileManager.moveItem(at: source, to: target)
                }
                if target != wanted {
                    renamed[AttachmentImporter.linkDestination(for: wanted, relativeTo: directory)] = AttachmentImporter.linkDestination(for: target, relativeTo: directory)
                }
            } catch {
                failure = failure ?? error
            }
        }
        if let failure { throw failure }
        return renamed
    }

    private static let climbingLink = try! NSRegularExpression(pattern: #"\]\(((?:\.\./)+[^)\s]*)\)"#)

    /// `text` with the links that climb out of `scratchFolder` to a file that is there (a Markdown
    /// file dropped into an untitled document is linked where it is) written from `directory`, where
    /// the document is saved: `../../…/Users/me/notes/other.md` from the scratch folder, `other.md`
    /// from the notes. Links that lead nowhere stay as typed.
    static func rebasingLinks(in text: String, from scratchFolder: URL, to directory: URL) -> String {
        let source = text as NSString
        var result = text
        for match in climbingLink.matches(in: text, range: NSRange(location: 0, length: source.length)).reversed() {
            let destination = source.substring(with: match.range(at: 1))
            guard let path = destination.removingPercentEncoding, let range = Range(match.range(at: 1), in: result) else { continue }
            let target = URL(fileURLWithPath: path, relativeTo: scratchFolder).standardizedFileURL
            guard FileManager.default.fileExists(atPath: target.path) else { continue }
            result.replaceSubrange(range, with: AttachmentImporter.linkDestination(for: target, relativeTo: directory))
        }
        return result
    }

    /// `url`'s standardized path without the `/private` in front of `/var`, `/tmp` and `/etc`, whether
    /// the file exists or not (`standardizedFileURL` drops it only for one that does), so the folder and
    /// a scratch file that is gone still compare.
    private static func canonicalPath(_ url: URL) -> String {
        var path = url.standardizedFileURL.path
        for prefix in ["/private/var/", "/private/tmp/", "/private/etc/"] where path.hasPrefix(prefix) {
            path.removeFirst("/private".count)
        }
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return path
    }
}
