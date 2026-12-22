import Foundation
@testable import LidAwakeGuard

/// A switch that records what it was told and can be changed behind the guard's back.
final class RecordingSwitch: SleepSwitch {
    var isOn: Bool?
    var calls: [String] = []

    func set(on: Bool) {
        isOn = on
        calls.append(on ? "on" : "off")
    }

    func sleepNow() {
        calls.append("sleep")
    }
}
