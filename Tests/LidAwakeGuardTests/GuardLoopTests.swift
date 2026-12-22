import Foundation
import Testing
import LidAwakeCore
@testable import LidAwakeGuard

/// A guard wired to fakes, with its two files in a temporary folder.
private final class Rig {
    let directory = makeTemporaryDirectory()
    let sensors = FakeSensors(FakeReadings())
    let sleepSwitch = RecordingSwitch()
    let loop: GuardLoop
    var requestPath: String { directory + "/hold" }
    var statusPath: String { directory + "/status.json" }
    var logPath: String { directory + "/guard.log" }

    init(statusPath: String? = nil) {
        let directory = self.directory
        loop = GuardLoop(
            configuration: .init(requestPath: directory + "/hold", statusPath: statusPath ?? directory + "/status.json",
                                 ownerUID: getuid(), limits: Limits()),
            sensors: sensors, sleepSwitch: sleepSwitch, log: GuardLog(path: directory + "/guard.log"))
    }

    deinit { try? FileManager.default.removeItem(atPath: directory) }

    func request(_ line: String) { write(line, to: requestPath) }
    func status() -> Status? { FileManager.default.contents(atPath: statusPath).flatMap(StatusFile.decode) }
    func log() -> String { (try? String(contentsOfFile: logPath, encoding: .utf8)) ?? "" }
}

@Test func startingTurnsTheSwitchOffWhateverWasLeftBehind() {
    let rig = Rig()
    rig.sleepSwitch.isOn = true
    rig.loop.start()
    #expect(rig.sleepSwitch.calls == ["off"])
    #expect(rig.sleepSwitch.isOn == false)
}

@Test func aHoldRequestTurnsTheSwitchOnAndIsReported() {
    let rig = Rig()
    rig.loop.start()
    rig.request("v1 hold 2")
    rig.loop.tick()
    #expect(rig.sleepSwitch.isOn == true)
    #expect(rig.status()?.phase == .holding)
    #expect(rig.status()?.switchOn == true)
    #expect(rig.log().contains("idle -> holding"))
}

@Test func withoutARequestTheSwitchStaysOff() {
    let rig = Rig()
    rig.loop.start()
    rig.loop.tick()
    #expect(rig.sleepSwitch.calls == ["off"])
    #expect(rig.status()?.phase == .idle)
}

@Test func aReleaseWithTheLidShutTurnsTheSwitchOffThenSleeps() {
    let rig = Rig()
    rig.loop.start()
    rig.request("v1 hold 1")
    rig.loop.tick()
    rig.sensors.readings.lidClosed = true
    rig.loop.tick()
    rig.request("v1 release finished")
    rig.loop.tick()
    #expect(rig.sleepSwitch.calls == ["off", "on", "off", "sleep"])
    #expect(rig.status()?.lastRun?.reason == .finished)
    #expect(rig.log().contains("holding -> idle reason=finished lid=shut"))
}

@Test func anUnreadableBatteryNeverTurnsTheSwitchOn() {
    let rig = Rig()
    rig.sensors.readings.batteryPercent = 0   // what SystemSensors reports when it cannot read the battery
    rig.loop.start()
    rig.request("v1 hold 1")
    rig.loop.tick()
    #expect(rig.sleepSwitch.isOn == false)
    #expect(rig.status()?.reason == .batteryLow)
}

@Test func theDisplayStateOutlivesASilentApp() throws {
    let rig = Rig()
    rig.loop.start()
    rig.sensors.readings.lidClosed = true
    rig.request("v1 hold 1 ext")
    rig.loop.tick()
    try FileManager.default.removeItem(atPath: rig.requestPath)
    rig.loop.tick()
    // The app is gone at a desk with a monitor: switch off, but the Mac is not put to sleep.
    #expect(rig.sleepSwitch.calls == ["off", "on", "off"])
    #expect(rig.status()?.externalDisplay == true)
}

@Test func aSwitchChangedBehindTheGuardsBackIsPutRight() {
    let rig = Rig()
    rig.loop.start()
    rig.request("v1 hold 1")
    rig.loop.tick()
    rig.sleepSwitch.isOn = false
    rig.request("v1 hold 1")
    rig.loop.tick()
    #expect(rig.sleepSwitch.isOn == true)

    rig.request("v1 release off")
    rig.loop.tick()
    rig.sleepSwitch.isOn = true
    rig.loop.tick()
    #expect(rig.sleepSwitch.isOn == false)
}

@Test func aStatusFileThatCannotBeWrittenDoesNotStopTheGuard() {
    let rig = Rig(statusPath: "/nonexistent-\(UUID().uuidString)/status.json")
    rig.loop.start()
    rig.request("v1 hold 1")
    rig.loop.tick()
    rig.loop.tick()
    #expect(rig.sleepSwitch.isOn == true)
    #expect(rig.log().components(separatedBy: "cannot write status").count == 2)
}

@Test func heatChangesAreLogged() {
    let rig = Rig()
    rig.loop.start()
    rig.loop.tick()
    rig.sensors.readings.heatLevel = 1
    rig.loop.tick()
    #expect(rig.log().contains("heat 0 -> 1 lid=open charger=off"))
}

@Test func stoppingTurnsTheSwitchOff() {
    let rig = Rig()
    rig.loop.start()
    rig.request("v1 hold 1")
    rig.loop.tick()
    rig.loop.stop()
    #expect(rig.sleepSwitch.isOn == false)
    #expect(rig.sleepSwitch.calls.last == "off")
}
