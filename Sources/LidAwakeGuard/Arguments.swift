import Foundation
import LidAwakeCore

/// Readings given on the command line in place of the Mac's sensors. Dry-run only.
struct FakeReadings: Equatable {
    var lidClosed = false
    var onCharger = false
    var batteryPercent = 80
    var heatLevel = 0
}

struct ArgumentError: Error, Equatable, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// The guard's start-up arguments. Spec 3.4: the limits are set here, in the
/// root-owned launch file, and nowhere else.
struct Arguments: Equatable {
    static let installedRunDirectory = "/var/run/lid-awake"
    static let installedLogPath = "/var/log/lid-awake.log"

    /// The user whose request file the guard accepts.
    var ownerUID: uid_t
    var dryRun = false
    var runDirectory = Arguments.installedRunDirectory
    var limits = Limits()
    var fake: FakeReadings? = nil

    static func parse(_ arguments: [String], currentUID: uid_t) throws -> Arguments {
        var uid: uid_t? = nil
        var dryRun = false
        var runDirectory: String? = nil
        var limits = Limits()
        var fake: FakeReadings? = nil

        var index = 0
        func value(of flag: String) throws -> String {
            index += 1
            guard index < arguments.count else { throw ArgumentError("\(flag) needs a value") }
            return arguments[index]
        }
        func number(of flag: String, in range: ClosedRange<Int>) throws -> Int {
            let text = try value(of: flag)
            guard let number = Int(text), range.contains(number) else {
                throw ArgumentError("\(flag) must be a whole number from \(range.lowerBound) to \(range.upperBound), not '\(text)'")
            }
            return number
        }

        while index < arguments.count {
            let flag = arguments[index]
            switch flag {
            case "--dry-run":
                dryRun = true
            case "--uid":
                let text = try value(of: flag)
                guard let parsed = uid_t(text) else { throw ArgumentError("--uid must be a user id, not '\(text)'") }
                uid = parsed
            case "--run-dir":
                runDirectory = try value(of: flag)
            case "--battery-floor":
                limits.batteryFloorPercent = try number(of: flag, in: 5...95)
            case "--time-limit":
                limits.timeLimit = TimeInterval(try number(of: flag, in: 60...86_400))
            case "--heat-window":
                limits.heatOnBatteryWindow = TimeInterval(try number(of: flag, in: 0...3_600))
            case "--fake":
                fake = try parseFake(try value(of: flag))
            default:
                throw ArgumentError("unknown argument '\(flag)'")
            }
            index += 1
        }

        if dryRun {
            return Arguments(ownerUID: uid ?? currentUID, dryRun: true,
                             runDirectory: runDirectory ?? NSTemporaryDirectory() + "lid-awake-dry-run",
                             limits: limits, fake: fake)
        }
        // The installed guard only ever reads real sensors and its fixed folder.
        guard fake == nil else { throw ArgumentError("--fake is only allowed with --dry-run") }
        guard runDirectory == nil else { throw ArgumentError("--run-dir is only allowed with --dry-run") }
        guard let uid else { throw ArgumentError("--uid is required") }
        guard uid != 0 else { throw ArgumentError("--uid must be the user's id, not root's") }
        return Arguments(ownerUID: uid, limits: limits)
    }

    /// `battery=15,heat=2,lid=shut,charger=on`, in any order, each part optional.
    static func parseFake(_ text: String) throws -> FakeReadings {
        var fake = FakeReadings()
        for part in text.split(separator: ",", omittingEmptySubsequences: false) {
            let pair = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard pair.count == 2 else { throw ArgumentError("--fake part '\(part)' must look like key=value") }
            switch (pair[0], pair[1]) {
            case ("lid", "shut"): fake.lidClosed = true
            case ("lid", "open"): fake.lidClosed = false
            case ("charger", "on"): fake.onCharger = true
            case ("charger", "off"): fake.onCharger = false
            case ("battery", let value):
                guard let percent = Int(value), (0...100).contains(percent) else {
                    throw ArgumentError("--fake battery must be 0 to 100, not '\(value)'")
                }
                fake.batteryPercent = percent
            case ("heat", let value):
                guard let level = Int(value), (0...3).contains(level) else {
                    throw ArgumentError("--fake heat must be 0 to 3, not '\(value)'")
                }
                fake.heatLevel = level
            default:
                throw ArgumentError("--fake does not understand '\(part)'")
            }
        }
        return fake
    }
}
