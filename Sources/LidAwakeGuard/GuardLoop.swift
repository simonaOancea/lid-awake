import Foundation
import LidAwakeCore

/// One guard: reads, decides, acts, reports. Spec 4.2.
final class GuardLoop {
    struct Configuration {
        var requestPath: String
        var statusPath: String
        var ownerUID: uid_t
        var limits: Limits
    }

    private let configuration: Configuration
    private let sensors: Sensors
    private let sleepSwitch: SleepSwitch
    private let log: GuardLog

    private(set) var state = GuardState()
    /// The display state from the last request that carried one. It outlives a
    /// silent app, so a crash at a desk with a monitor never sleeps the Mac.
    private var externalDisplay = false
    /// The last valid hold and when its file was written. A request that cannot
    /// be read on one tick is not silence: this hold stands until it is older
    /// than the timeout, counted from when the app wrote it.
    private var lastHold: (request: Request, modified: Date)?
    private var lastHeatLevel: Int?
    private var statusWriteFailed = false
    private var lidReadFailed = false

    init(configuration: Configuration, sensors: Sensors, sleepSwitch: SleepSwitch, log: GuardLog) {
        self.configuration = configuration
        self.sensors = sensors
        self.sleepSwitch = sleepSwitch
        self.log = log
    }

    /// The guard always begins with the switch off, whatever a previous run left behind.
    func start(now: Date = Date()) {
        sleepSwitch.set(on: false)
        log.write("started; switch off", now: now)
    }

    func stop(now: Date = Date()) {
        sleepSwitch.set(on: false)
        log.write("stopping; switch off", now: now)
    }

    func tick(now: Date = Date()) {
        let timeout = configuration.limits.requestTimeout
        let read = RequestReader.readDetailed(path: configuration.requestPath, ownerUID: configuration.ownerUID,
                                              now: now, timeout: timeout)
        var request = read.request
        switch request {
        case .hold:
            if let modified = read.modified { lastHold = (request, modified) }
        case .release:
            lastHold = nil
        case .none:
            // A file caught half-written, or missing for a moment, reads as no
            // request. The app has only gone silent once its last hold is too old.
            if let last = lastHold,
               (-RequestReader.futureSkew...timeout).contains(now.timeIntervalSince(last.modified)) {
                request = last.request
            } else {
                lastHold = nil
            }
        }
        if let reported = request.externalDisplay { externalDisplay = reported }

        // Without the lid the guard cannot tell a bag from a desk. It does not
        // hold, and because the lid then counts as open, it never sleeps the Mac.
        let lid = sensors.lidClosed()
        if lid == nil {
            if !lidReadFailed { log.write("cannot read the lid; not holding", now: now) }
            request = .none
            lastHold = nil
        }
        lidReadFailed = lid == nil

        let power = sensors.power()
        let readings = Readings(request: request, lidClosed: lid ?? false, externalDisplay: externalDisplay,
                                onCharger: power.onCharger, batteryPercent: power.batteryPercent,
                                heatLevel: sensors.heatLevel())

        let (next, actions) = GuardPolicy.step(state, readings, now: now, limits: configuration.limits)

        // The guard owns the switch: it sets it to what the state calls for on
        // every tick, which also repairs a failed command or an outside change.
        if sleepSwitch.isOn != next.switchOn { sleepSwitch.set(on: next.switchOn) }
        if actions.contains(.sleepNow) {
            if sleepSwitch.isOn == true {
                // The Mac refuses to sleep while the switch is on. The sleep
                // stays owed, and the policy asks for it again on the next tick.
                log.write("sleep postponed: the switch is still on", now: now)
            } else {
                if state.sleepOwed { log.write("still awake with the lid shut; asking for sleep again", now: now) }
                sleepSwitch.sleepNow()
            }
        }

        if next.phase != state.phase || next.reason != state.reason {
            // A run that ended on this tick explains a return to idle.
            let ended = next.lastRun != state.lastRun ? next.lastRun?.reason : nil
            log.write("\(state.phase.rawValue) -> \(next.phase.rawValue)"
                      + " reason=\((next.reason ?? ended)?.rawValue ?? "none")"
                      + " lid=\(readings.lidShut ? "shut" : "open")"
                      + " charger=\(readings.onCharger ? "on" : "off")"
                      + " battery=\(readings.batteryPercent)% heat=\(readings.heatLevel)", now: now)
        }
        if let previous = lastHeatLevel, previous != readings.heatLevel {
            log.write("heat \(previous) -> \(readings.heatLevel) lid=\(readings.lidShut ? "shut" : "open")"
                      + " charger=\(readings.onCharger ? "on" : "off")", now: now)
        }
        lastHeatLevel = readings.heatLevel
        state = next

        let status = StatusFile.encode(Status(state: next, readings: readings, now: now))
        do {
            try status.write(to: URL(fileURLWithPath: configuration.statusPath), options: .atomic)
            statusWriteFailed = false
        } catch {
            // The status file is for display. Failing to write it must not stop the guard.
            if !statusWriteFailed { log.write("cannot write status: \(error.localizedDescription)", now: now) }
            statusWriteFailed = true
        }
    }
}
