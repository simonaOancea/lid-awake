import Foundation
@testable import LidAwakeGuard

/// A switch that records what it was told and can be changed behind the guard's back.
final class RecordingSwitch: SleepSwitch {
    var isOn: Bool?
    var calls: [String] = []
    /// The next `set` does nothing, as a failed `pmset` would.
    var failNextSet = false

    func set(on: Bool) {
        if failNextSet {
            failNextSet = false
            calls.append(on ? "on(failed)" : "off(failed)")
            return
        }
        isOn = on
        calls.append(on ? "on" : "off")
    }

    func sleepNow() {
        calls.append("sleep")
    }
}
