import AppKit
import notify
import UncialCore

/// What the `uncial` command asks of the app for one file beyond opening it: a mode (`--mode`), a line
/// (`--line`), word when the file's window closes (`--wait`). The command writes it as a small file
/// into `CommandLineRequests.directory` and then hands the file to `open`:
///
///     version=1
///     mode=raw
///     line=12
///     wait=/…/requests/<id>.fifo
///     file=/Users/me/notes/todo.md
///
/// `file` comes last and is the rest of its line, so a path may hold anything but a line break (the
/// command refuses one).
struct CommandLineRequest: Equatable {
    static let version = "1"

    /// The file, by the absolute path the command opens it with.
    var file: String
    var mode: EditorMode?
    /// 1-based.
    var line: Int?
    /// The FIFO the command reads until the window closes.
    var wait: String?

    init(file: String, mode: EditorMode? = nil, line: Int? = nil, wait: String? = nil) {
        self.file = file
        self.mode = mode
        self.line = line
        self.wait = wait
    }

    /// Reads a request file's text; nil for another version of the format, or without an absolute `file`.
    /// A value that says nothing (a mode this copy does not know, line 0) is left out.
    init?(_ text: String) {
        var values: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            guard let separator = line.firstIndex(of: "=") else { continue }
            values[String(line[..<separator])] = String(line[line.index(after: separator)...])
        }
        guard values["version"] == Self.version, let file = values["file"], file.hasPrefix("/") else { return nil }
        self.file = file
        mode = values["mode"].flatMap { EditorMode(commandLineName: $0) }
        line = values["line"].flatMap { Int($0) }.flatMap { $0 > 0 ? $0 : nil }
        wait = values["wait"].flatMap { $0.hasPrefix("/") ? $0 : nil }
    }
}

extension EditorMode {
    /// The mode's name on the command line: `uncial --mode raw`.
    var commandLineName: String {
        switch self {
        case .readOnly: "read"
        case .livePreview: "live"
        case .split: "split"
        case .rawEditor: "raw"
        }
    }

    init?(commandLineName: String) {
        guard let mode = Self.allCases.first(where: { $0.commandLineName == commandLineName }) else { return nil }
        self = mode
    }
}

/// The app's end of `uncial --wait`: the command reads a FIFO until `release()` writes to it. The FIFO
/// is held open from the moment the request is taken, so the command's read also ends, with nothing
/// read, when the app dies before the window closes; it then reports that instead of waiting on.
final class CommandLineWaiter {
    private var descriptor: Int32

    /// Opens the FIFO at `path`: one inside `directory` that the command is reading. Without a reader
    /// the open fails (the command is gone), and so does a path that is anything else: a request names
    /// the file, and the app writes to it.
    init?(path: String, in directory: URL) {
        let folder = (path as NSString).deletingLastPathComponent
        guard CommandLineRequests.canonical(folder) == CommandLineRequests.canonical(directory.path) else { return nil }
        let descriptor = Darwin.open(path, O_WRONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        var status = stat()
        guard fstat(descriptor, &status) == 0, status.st_mode & S_IFMT == S_IFIFO else {
            Darwin.close(descriptor)
            return nil
        }
        // A command killed while it waits leaves a FIFO nobody reads: the write then fails with EPIPE
        // instead of ending the app with SIGPIPE.
        _ = fcntl(descriptor, F_SETNOSIGPIPE, 1)
        self.descriptor = descriptor
    }

    /// Tells the command its window closed. Once; later calls do nothing.
    func release() {
        guard descriptor >= 0 else { return }
        let message = Array("closed\n".utf8)
        _ = message.withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) }
        Darwin.close(descriptor)
        descriptor = -1
    }

    deinit {
        if descriptor >= 0 { Darwin.close(descriptor) }
    }
}

/// The requests the `uncial` command leaves for the app, and the commands waiting for a window to close.
///
/// A request finds its window in one of two ways. The command writes the request before it hands the
/// file to `open`, so a window that appears looks its document up here (`DocumentWindowGuard.install`).
/// A document that is open already brings no new window, and the system does not even tell the app's
/// delegate about a Markdown file it hands over (probed 2026-12-11); so the command also posts a
/// Darwin notification, on which the app looks through the requests for every open document
/// (`listen`). Taking a request removes its file, which is how the command knows Uncial has it.
final class CommandLineRequests {
    /// The command's requests, in the user's temporary folder.
    static let shared = CommandLineRequests(directory: defaultDirectory)
    /// What the command posts (`notifyutil -p`) once its requests are written and its files handed to `open`.
    static let notification = "com.maksimradaev.uncial.request"

    /// `<DARWIN_USER_TEMP_DIR>com.maksimradaev.uncial/requests`, where the command writes: a folder only
    /// the user reads, which the system empties on its own. Asked of `confstr`, as the command asks
    /// `getconf`; `TMPDIR` and `NSTemporaryDirectory()` can differ from process to process. (Not the App
    /// Group container: a shell is no member of the group, and macOS asks the user before it lets one in.)
    static var defaultDirectory: URL {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let temporary = confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count) > 0 ? String(cString: buffer) : NSTemporaryDirectory()
        return URL(fileURLWithPath: temporary, isDirectory: true).appendingPathComponent("com.maksimradaev.uncial/requests", isDirectory: true)
    }

    /// A request older than this found no window (its file did not open) or was left by a command that
    /// is gone; a waiting command gives up, and removes its requests, after a minute. It is dropped, so
    /// that it does not set the mode of whoever opens the file next.
    static let lifetime: TimeInterval = 120

    let directory: URL
    /// The commands still waiting; their windows' guards keep them.
    private let waiters = NSHashTable<CommandLineWaiter>.weakObjects()
    private var terminationObserver: NSObjectProtocol?
    private var notificationToken: Int32?

    init(directory: URL) {
        self.directory = directory
        // A window that is still open when the app quits goes with it: its commands wait no longer.
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.releaseAll() }
        }
    }

    deinit {
        if let terminationObserver {
            NotificationCenter.default.removeObserver(terminationObserver)
        }
        if let notificationToken {
            notify_cancel(notificationToken)
        }
    }

    /// From now on `deliver` runs, on the main actor, whenever the command posts `name`: the app then
    /// hands every open document its requests (`DocumentWindowGuard.deliverRequests`).
    func listen(for name: String = CommandLineRequests.notification, deliver: @escaping @MainActor () -> Void) {
        if let notificationToken {
            notify_cancel(notificationToken)
        }
        var token: Int32 = 0
        let status = notify_register_dispatch(name, &token, .main) { _ in
            MainActor.assumeIsolated { deliver() }
        }
        notificationToken = status == NOTIFY_STATUS_OK ? token : nil
    }

    /// A request taken out of the folder, with the command waiting on it when there is one.
    struct Claim {
        let request: CommandLineRequest
        let waiter: CommandLineWaiter?
    }

    /// Takes the requests for `file` out of the folder, oldest first. The file is matched with symbolic
    /// links resolved on both sides: `open` resolves them before the app sees the path. A waiting
    /// command's FIFO is opened before its request file goes, so the command is never told Uncial has
    /// the request while nothing holds its FIFO.
    func claim(for file: URL) -> [Claim] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return [] }
        let wanted = Self.canonical(file.path)
        var found: [(written: Date, url: URL, request: CommandLineRequest)] = []
        for name in names where name.hasSuffix(".request") {
            let url = directory.appendingPathComponent(name)
            guard let written = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date else { continue }
            guard Date().timeIntervalSince(written) <= Self.lifetime else {
                try? FileManager.default.removeItem(at: url)
                continue
            }
            guard let text = try? String(contentsOf: url, encoding: .utf8), let request = CommandLineRequest(text),
                  Self.canonical(request.file) == wanted else { continue }
            found.append((written, url, request))
        }
        return found.sorted { ($0.written, $0.url.lastPathComponent) < ($1.written, $1.url.lastPathComponent) }.map { entry in
            let waiter = entry.request.wait.flatMap { CommandLineWaiter(path: $0, in: directory) }
            if let waiter { waiters.add(waiter) }
            try? FileManager.default.removeItem(at: entry.url)
            return Claim(request: entry.request, waiter: waiter)
        }
    }

    /// Hands the window of `guardian` what the command asked for its document: the mode and the line go
    /// to the model, which the window's view follows, and the waiting commands to the guard, which
    /// releases them when the window closes. Of several requests the last mode and the last line count.
    func deliver(to guardian: DocumentWindowGuard) {
        guard let model = guardian.model, model.isOpen, let file = model.fileURL else { return }
        let claims = claim(for: file)
        guard !claims.isEmpty else { return }
        guardian.keep(claims.compactMap(\.waiter))
        model.present(mode: claims.last { $0.request.mode != nil }?.request.mode,
                      line: claims.last { $0.request.line != nil }?.request.line,
                      isEditing: claims.contains { $0.request.wait != nil })
    }

    /// Every waiting command is told its window closed.
    func releaseAll() {
        waiters.allObjects.forEach { $0.release() }
    }

    /// `path` with every symbolic link resolved, as `realpath` writes it; `path` itself when nothing is there.
    nonisolated static func canonical(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}
