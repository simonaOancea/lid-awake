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
    let start = Date()
    rig.loop.start()
    rig.sensors.readings.lidClosed = true
    rig.request("v1 hold 1 ext")
    rig.loop.tick(now: start)
    try FileManager.default.removeItem(atPath: rig.requestPath)
    rig.loop.tick(now: start.addingTimeInterval(31))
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

// MARK: A sleep that is owed

@Test func aFailedSwitchOffStillEndsInSleep() {
    let rig = Rig()
    rig.loop.start()
    rig.request("v1 hold 1")
    rig.loop.tick()
    rig.sensors.readings.lidClosed = true
    rig.loop.tick()
    rig.request("v1 release finished")
    rig.sleepSwitch.failNextSet = true
    rig.loop.tick()
    // The switch is still on, so "sleep now" would be refused. The guard waits.
    #expect(rig.sleepSwitch.calls == ["off", "on", "off(failed)"])
    #expect(rig.log().contains("sleep postponed"))
    rig.loop.tick()
    #expect(rig.sleepSwitch.calls == ["off", "on", "off(failed)", "off", "sleep"])
    rig.loop.tick()
    // Still awake with the lid shut: it asks again.
    #expect(rig.sleepSwitch.calls == ["off", "on", "off(failed)", "off", "sleep", "sleep"])
}

@Test func anUnreadableLidNeverHoldsAndNeverSleepsTheMac() {
    let rig = Rig()
    rig.loop.start()
    rig.request("v1 hold 1")
    rig.loop.tick()
    #expect(rig.sleepSwitch.isOn == true)
    rig.sensors.lidUnreadable = true
    rig.request("v1 hold 1")
    rig.loop.tick()
    #expect(rig.sleepSwitch.isOn == false)
    rig.request("v1 release finished")
    rig.loop.tick()
    rig.request("v1 hold 1")
    rig.loop.tick()
    #expect(rig.sleepSwitch.isOn == false)
    #expect(!rig.sleepSwitch.calls.contains("sleep"))
    #expect(rig.log().contains("cannot read the lid"))
}

// MARK: A request that cannot be read for a moment

@Test func oneUnreadableRequestDoesNotEndTheRun() throws {
    let rig = Rig()
    rig.loop.start()
    rig.sensors.readings.lidClosed = true
    rig.request("v1 hold 1")
    rig.loop.tick()
    rig.request("")   // caught half-written: truncated, not yet filled in
    rig.loop.tick()
    #expect(rig.sleepSwitch.calls == ["off", "on"])
    #expect(rig.status()?.phase == .holding)
    try FileManager.default.removeItem(atPath: rig.requestPath)   // or missing for a moment
    rig.loop.tick()
    #expect(rig.sleepSwitch.calls == ["off", "on"])
}

@Test func silenceIsStillNoticedThirtySecondsAfterTheLastRequest() throws {
    let rig = Rig()
    let start = Date()
    rig.loop.start()
    rig.sensors.readings.lidClosed = true
    write("v1 hold 1", to: rig.requestPath, modified: start.addingTimeInterval(-20))
    rig.loop.tick(now: start)
    try FileManager.default.removeItem(atPath: rig.requestPath)
    rig.loop.tick(now: start.addingTimeInterval(5))    // 25 s after the last request: still holding
    #expect(rig.sleepSwitch.isOn == true)
    rig.loop.tick(now: start.addingTimeInterval(11))   // 31 s after it: the app is gone
    #expect(rig.sleepSwitch.calls == ["off", "on", "off", "sleep"])
    #expect(rig.status()?.lastRun?.reason == .toolProblem)
}

@Test func anUnchangedFileGoesStaleThirtySecondsAfterItWasWritten() {
    // The guard's memory of the last request must not stretch the timeout.
    let rig = Rig()
    let start = Date()
    rig.loop.start()
    write("v1 hold 1", to: rig.requestPath, modified: start)
    rig.loop.tick(now: start)
    rig.loop.tick(now: start.addingTimeInterval(29))
    #expect(rig.sleepSwitch.isOn == true)
    rig.loop.tick(now: start.addingTimeInterval(31))
    #expect(rig.sleepSwitch.isOn == false)
}

@Test func aReleaseIsNeverOverriddenByAnEarlierHold() {
    let rig = Rig()
    rig.loop.start()
    rig.request("v1 hold 1")
    rig.loop.tick()
    rig.request("v1 release off")
    rig.loop.tick()
    rig.request("")
    rig.loop.tick()
    #expect(rig.sleepSwitch.isOn == false)
    #expect(rig.status()?.phase == .idle)
}
