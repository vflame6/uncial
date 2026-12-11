import Foundation

/// Where a file really is, for the question whether it lies in a folder. A path can reach a file
/// through a symbolic link (anywhere on the way, or as the file itself), through `..` behind one, in
/// another case than the one stored (APFS takes any), or through `/tmp` for `/private/tmp`; the path
/// the file system itself gives for the file, with all of that resolved, is what is compared.
enum FileLocation {
    /// The names on the way from the root to `url`, as `realpath(3)` gives them when the file is
    /// there: every symbolic link followed, the last one too, `..` taken the way the kernel takes it
    /// (from where a link leads, not from where it stands), every name in the case it is stored in.
    /// (The URL's `canonicalPath` leaves a link that is the file itself unfollowed, probed
    /// 2026-12-11.) A file that is not there, or one this process may not look at (a folder, from the
    /// Quick Look sandbox), keeps the names it was given, with `.` and `..` worked out.
    static func components(of url: URL) -> [String] {
        let path = url.path
        if let resolved = realpath(path, nil) {
            defer { free(resolved) }
            return lexicalComponents(of: String(cString: resolved))
        }
        return lexicalComponents(of: path)
    }

    /// `path` split at its slashes, `.` dropped and `..` taking the name before it away. Nothing is
    /// asked of the file system: Foundation's own standardizing drops a leading `/private` when the
    /// rest exists, which would make a stored path and a looked-up one disagree.
    static func lexicalComponents(of path: String) -> [String] {
        var components: [String] = []
        for name in path.split(separator: "/", omittingEmptySubsequences: true) {
            switch name {
            case ".": continue
            case "..": if !components.isEmpty { components.removeLast() }
            default: components.append(String(name))
            }
        }
        return components
    }

    /// Whether `file` lies in `folder`, at any depth; a folder does not lie in itself.
    static func isInside(_ file: URL, folder: URL) -> Bool {
        isInside(components(of: file), folder: components(of: folder))
    }

    static func isInside(_ file: [String], folder: [String]) -> Bool {
        file.count > folder.count && file.starts(with: folder)
    }
}

/// The folders whose documents may load from the web without asking (Settings ▸ General ▸ Privacy ▸
/// Trusted Folders), for a reader who keeps remote content off and has places of their own, such as
/// their notes or their repositories. A document in one, at any depth, loads its remote images in the
/// window, in Live Preview and in Quick Look, where no button can be offered.
///
/// A folder is kept as the path the file system has for it at the time it is added, and a document is
/// asked about by the path the file system has for it then: a link in a trusted folder to a file
/// elsewhere is elsewhere, and so is a document in a folder that only starts with a trusted one's name.
public struct TrustedFolders: Equatable, Sendable {
    /// The folders' absolute paths, in the order they were added, each once.
    public let paths: [String]

    /// Folders by their stored paths; what is no absolute path is dropped. Nothing is asked of the
    /// file system here: the paths are the ones `adding(_:)` made.
    public init(paths: [String] = []) {
        var seen: Set<String> = []
        self.paths = paths.compactMap { path in
            guard path.hasPrefix("/") else { return nil }
            let clean = "/" + FileLocation.lexicalComponents(of: path).joined(separator: "/")
            return seen.insert(clean).inserted ? clean : nil
        }
    }

    public var isEmpty: Bool { paths.isEmpty }

    /// Whether `file` lies in one of the folders. Without folders nothing is asked of the file system.
    public func contains(_ file: URL?) -> Bool {
        guard let file, file.isFileURL, !paths.isEmpty else { return false }
        let target = FileLocation.components(of: file)
        return paths.contains { FileLocation.isInside(target, folder: FileLocation.lexicalComponents(of: $0)) }
    }

    /// With `folders` trusted too, each by the path the file system has for it now.
    public func adding(_ folders: [URL]) -> TrustedFolders {
        TrustedFolders(paths: paths + folders.filter(\.isFileURL).map { "/" + FileLocation.components(of: $0).joined(separator: "/") })
    }

    /// Without the folder stored as `path`.
    public func removing(_ path: String) -> TrustedFolders {
        TrustedFolders(paths: paths.filter { $0 != path })
    }
}

/// Whether a document may load images and other files from the web. One rule for every place that
/// shows one: the app's windows, Live Preview and Quick Look.
public enum RemoteContentPolicy {
    /// True when the app's setting lets every document (`setting`, off unless the reader turned it
    /// on), when the reader asked for it in this document's window (`override`; Quick Look has no
    /// such button), or when `file` lies in a trusted folder.
    public static func allows(file: URL?, setting: Bool, override: Bool = false, trusted: TrustedFolders = TrustedFolders()) -> Bool {
        setting || override || trusted.contains(file)
    }
}
