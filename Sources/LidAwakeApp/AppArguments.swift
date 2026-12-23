import Foundation

struct AppArgumentError: Error, Equatable, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// The app's start-up arguments. The installed app is started with none.
struct AppArguments: Equatable {
    static let installedRunDirectory = "/var/run/lid-awake"

    /// A dry run meets a dry-run guard in its temporary folder, keeps its own
    /// preferences and log, and prints messages instead of sending them.
    var dryRun = false
    var runDirectory = AppArguments.installedRunDirectory
    var sessionsDirectory: String

    var requestPath: String { runDirectory + "/request/hold" }
    var statusPath: String { runDirectory + "/status.json" }

    static func parse(_ arguments: [String], home: String) throws -> AppArguments {
        var dryRun = false
        var runDirectory: String? = nil
        var sessionsDirectory: String? = nil

        var index = 0
        func value(of flag: String) throws -> String {
            index += 1
            guard index < arguments.count else { throw AppArgumentError("\(flag) needs a value") }
            return arguments[index]
        }
        while index < arguments.count {
            let flag = arguments[index]
            switch flag {
            case "--dry-run": dryRun = true
            case "--run-dir": runDirectory = try value(of: flag)
            case "--sessions-dir": sessionsDirectory = try value(of: flag)
            default: throw AppArgumentError("unknown argument '\(flag)'")
            }
            index += 1
        }

        if dryRun {
            // The same default folder as `lid-awake-guard --dry-run`, so the two meet without arguments.
            return AppArguments(dryRun: true,
                                runDirectory: runDirectory ?? NSTemporaryDirectory() + "lid-awake-dry-run",
                                sessionsDirectory: sessionsDirectory ?? home + "/.claude/sessions")
        }
        // The installed app only ever talks to the installed guard and reads the real sessions.
        guard runDirectory == nil else { throw AppArgumentError("--run-dir is only allowed with --dry-run") }
        guard sessionsDirectory == nil else { throw AppArgumentError("--sessions-dir is only allowed with --dry-run") }
        return AppArguments(sessionsDirectory: home + "/.claude/sessions")
    }
}
