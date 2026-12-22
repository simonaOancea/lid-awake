import Foundation

/// The lid-sleep switch and the "sleep now" command.
protocol SleepSwitch: AnyObject {
    /// The switch as the system reports it. Nil when it cannot be read and was never set.
    var isOn: Bool? { get }
    func set(on: Bool)
    func sleepNow()
}

/// The real switch: `pmset disablesleep`. Needs root.
final class PmsetSwitch: SleepSwitch {
    private let log: GuardLog
    private var lastSet: Bool?

    init(log: GuardLog) {
        self.log = log
    }

    var isOn: Bool? {
        (powerRootProperty("SleepDisabled") as? Bool) ?? lastSet
    }

    func set(on: Bool) {
        if run(["-a", "disablesleep", on ? "1" : "0"]) { lastSet = on }
    }

    func sleepNow() {
        run(["sleepnow"])
    }

    @discardableResult
    private func run(_ arguments: [String]) -> Bool {
        let command = "pmset " + arguments.joined(separator: " ")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            log.write("\(command) could not start: \(error.localizedDescription)")
            return false
        }
        guard process.terminationStatus == 0 else {
            log.write("\(command) failed with status \(process.terminationStatus)")
            return false
        }
        return true
    }
}

/// Dry run: says what it would do and remembers it.
final class DryRunSwitch: SleepSwitch {
    private let log: GuardLog
    private(set) var isOn: Bool?

    init(log: GuardLog) {
        self.log = log
    }

    func set(on: Bool) {
        isOn = on
        log.write("dry run: would run pmset -a disablesleep \(on ? 1 : 0)")
    }

    func sleepNow() {
        log.write("dry run: would run pmset sleepnow")
    }
}
