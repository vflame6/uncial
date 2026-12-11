import SwiftUI

/// Where the process starts. `Uncial --export …`, which the `uncial` command runs, writes its files and
/// exits without the app's windows, menus or delegate; anything else is the app.
@main
enum UncialMain {
    static func main() {
        switch ExportCommand.parse(CommandLine.arguments) {
        case .none:
            // Hosting the unit tests, the app shows nothing and takes no focus (`TestHost`).
            TestHost.prepare()
            UncialApp.main()
        case .export(let command):
            HeadlessExport.run(command)
        case .invalid(let message):
            FileHandle.standardError.write(Data("uncial: \(message)\n".utf8))
            exit(2)
        }
    }
}
