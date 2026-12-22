import Foundation
import IOKit
import IOKit.ps

/// What the guard measures itself. The display state is not here: the app
/// reports it in the request, because the guard runs outside the desktop session.
protocol Sensors {
    /// Nil when the lid cannot be read.
    func lidClosed() -> Bool?
    func power() -> (onCharger: Bool, batteryPercent: Int)
    /// 0 nominal, 1 fair, 2 serious, 3 critical.
    func heatLevel() -> Int
}

/// One property of the power-management root in the I/O registry.
func powerRootProperty(_ key: String) -> Any? {
    let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    guard root != 0 else { return nil }
    defer { IOObjectRelease(root) }
    return IORegistryEntryCreateCFProperty(root, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
}

/// The Mac's real sensors. Every reading that cannot be taken falls back to
/// the value that makes the guard stricter.
struct SystemSensors: Sensors {
    func lidClosed() -> Bool? {
        powerRootProperty("AppleClamshellState") as? Bool
    }

    func power() -> (onCharger: Bool, batteryPercent: Int) {
        // Unknown counts as an empty battery, so the switch stays off.
        let unknown = (onCharger: false, batteryPercent: 0)
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return unknown }
        for source in sources {
            guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = info[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = info[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            let onCharger = info[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            return (onCharger, current * 100 / maximum)
        }
        return unknown
    }

    func heatLevel() -> Int {
        ProcessInfo.processInfo.thermalState.rawValue
    }
}

/// Fixed readings for dry runs and tests.
final class FakeSensors: Sensors {
    var readings: FakeReadings
    var lidUnreadable = false

    init(_ readings: FakeReadings) {
        self.readings = readings
    }

    func lidClosed() -> Bool? { lidUnreadable ? nil : readings.lidClosed }
    func power() -> (onCharger: Bool, batteryPercent: Int) { (readings.onCharger, readings.batteryPercent) }
    func heatLevel() -> Int { readings.heatLevel }
}
