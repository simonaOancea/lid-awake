import Foundation

/// The app's entry point. Until the menu bar exists it only checks its arguments.
enum AppMain {
    static func run() -> Never {
        do {
            let arguments = try AppArguments.parse(Array(CommandLine.arguments.dropFirst()), home: NSHomeDirectory())
            print("lid-awake: nothing is wired up yet. It would meet the guard in \(arguments.runDirectory).")
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("lid-awake: \(error)\n".utf8))
            exit(64)
        }
    }
}
