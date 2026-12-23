import Foundation
import Testing
import LidAwakeCore
@testable import LidAwakeApp

private final class RecordingSounds: SoundPlaying {
    var played: [Sound] = []
    func play(_ sound: Sound) { played.append(sound) }
}

private final class RecordingMessenger: MessageSending {
    var sent: [(text: String, recipient: String)] = []
    var outcome = MessageOutcome.handedOver

    func send(_ text: String, to recipient: String, completion: @escaping (MessageOutcome) -> Void) {
        sent.append((text, recipient))
        completion(outcome)
    }
}

/// An app loop wired to fakes, with its files in a temporary folder.
private final class Rig {
    let directory = makeTemporaryDirectory()
    let temporary = TemporaryPreferences()
    let sounds = RecordingSounds()
    let messenger = RecordingMessenger()
    var external = false
    /// What macOS lists as displays, as the app would describe it.
    var displays = "built-in id=1 vendor=1552 model=41052"
    var shown: [Summary] = []
    private(set) var loop: AppLoop!

    var preferences: Preferences { temporary.preferences }
    var requestPath: String { directory + "/request/hold" }
    var statusPath: String { directory + "/status.json" }
    var logPath: String { directory + "/app.log" }

    init(requestFolder: Bool = true) {
        try? FileManager.default.createDirectory(atPath: directory + "/sessions", withIntermediateDirectories: true)
        if requestFolder {
            try? FileManager.default.createDirectory(atPath: directory + "/request", withIntermediateDirectories: true)
        }
        restart()
    }

    deinit { try? FileManager.default.removeItem(atPath: directory) }

    /// A new app over the same files and preferences, as after a crash.
    func restart(now: Date = testStart) {
        let scanner = SessionScanner(directory: directory + "/sessions", processes: {
            [sessionProcess(pid: 100), sessionProcess(pid: 200)]
        })
        loop = AppLoop(
            configuration: .init(requestPath: requestPath, statusPath: statusPath, timeZone: TimeZone(identifier: "UTC")),
            scanner: scanner, externalDisplay: { [unowned self] in self.external },
            describeDisplays: { [unowned self] in self.displays },
            preferences: preferences, sounds: sounds, messenger: messenger, log: AppLog(path: logPath),
            now: now, present: { [unowned self] in self.shown.append($0) })
    }

    func session(_ pid: Int32 = 100, _ status: String?, cwd: String = "/work/shop") {
        write(sessionRecord(pid: pid, status: status, cwd: cwd), to: directory + "/sessions/\(pid).json")
    }

    /// The status file as the guard would write it at `second`.
    func status(_ phase: Phase = .idle, lidClosed: Bool = false, lastRun: RunRecord? = nil, at second: TimeInterval = 0) {
        var state = GuardState()
        state.phase = phase
        state.lastRun = lastRun
        let readings = Readings(request: .none, lidClosed: lidClosed, externalDisplay: false,
                                onCharger: false, batteryPercent: 71, heatLevel: 0)
        try? StatusFile.encode(Status(state: state, readings: readings, now: testStart.addingTimeInterval(second)))
            .write(to: URL(fileURLWithPath: statusPath))
    }

    func tick(_ second: TimeInterval) { loop.tick(now: testStart.addingTimeInterval(second)) }
    func request() -> String? { contents(of: requestPath) }
    func log() -> String { contents(of: logPath) ?? "" }
}

private let earlier = RunRecord(lidShutAt: testStart.addingTimeInterval(-2_580), endedAt: testStart.addingTimeInterval(-600),
                                reason: .finished, batteryAtShut: 78, batteryAtEnd: 71)
private let later = RunRecord(lidShutAt: testStart.addingTimeInterval(60), endedAt: testStart.addingTimeInterval(2_100),
                              reason: .tooWarm, batteryAtShut: 78, batteryAtEnd: 70)

// MARK: The request

@Test func aWorkingSessionPutsAHoldInTheRequestFile() {
    let rig = Rig()
    rig.session(100, "busy")
    rig.status()
    rig.tick(0)
    #expect(rig.request() == "v1 hold 1\n")
    #expect(rig.log().contains("idle -> asking working=1"))
}

@Test func workThatBeginsWithTheLidAlreadyShutWritesNoRequest() {
    let rig = Rig()
    rig.session(100, "busy")
    rig.status(.idle, lidClosed: true)
    rig.tick(0)
    rig.status(.idle, lidClosed: true, at: 5)
    rig.tick(5)
    #expect(rig.request() == nil)
    #expect(rig.loop.state.phase == .idle)
    #expect(rig.log().components(separatedBy: "not holding: work began with the lid already shut working=1").count == 2)

    // The lid opens: the guard says so, and the work is asked for.
    rig.status(at: 6)
    rig.tick(6)
    #expect(rig.request() == "v1 hold 1\n")
}

@Test func anExternalDisplayIsReportedInTheRequest() {
    let rig = Rig()
    rig.external = true
    rig.session(100, "busy")
    rig.status()
    rig.tick(0)
    #expect(rig.request() == "v1 hold 1 ext\n")
    #expect(rig.log().contains("external display: in use"))
}

@Test func everyChangeOfTheDisplayListIsLogged() {
    // A wrong "external display" switches the guard's lid-shut rules off, so it has to be traceable.
    let rig = Rig()
    rig.tick(0)
    #expect(rig.log().contains("external display: none [built-in id=1 vendor=1552 model=41052]"))
    rig.displays = "no display online"
    rig.tick(1)
    #expect(rig.log().contains("external display: none [no display online]"))
    rig.external = true
    rig.displays = "external id=5 vendor=1 model=2"
    rig.tick(2)
    #expect(rig.log().contains("external display: in use [external id=5 vendor=1 model=2]"))
    rig.tick(3)
    #expect(rig.log().components(separatedBy: "external display:").count == 4)
}

@Test func theDetectorRunsEveryFiveSeconds() {
    let rig = Rig()
    rig.status()
    rig.tick(0)
    rig.session(100, "busy")
    rig.tick(1)
    rig.tick(4)
    #expect(rig.request() == nil)
    rig.tick(5)
    #expect(rig.request() == "v1 hold 1\n")
}

@Test func switchingOffInTheMenuReleasesAtTheNextTick() {
    let rig = Rig()
    rig.session(100, "busy")
    rig.status()
    rig.tick(0)
    rig.preferences.modeOn = false
    rig.tick(1)
    #expect(rig.request() == "v1 release off\n")
}

@Test func withoutTheGuardNothingIsAskedAndTheMenuSaysSo() {
    let rig = Rig(requestFolder: false)
    rig.session(100, "busy")
    for second in stride(from: 0.0, through: 20, by: 1) { rig.tick(second) }
    #expect(rig.loop.state.phase == .idle)
    #expect(rig.log().contains("cannot write the request") == false)
    #expect(rig.loop.menu.headline == "The guard is not running")

    // The guard is installed: its folder and its status appear, and the work is asked for.
    try? FileManager.default.createDirectory(atPath: rig.directory + "/request", withIntermediateDirectories: true)
    rig.status(at: 25)
    rig.tick(25)
    #expect(rig.request() == "v1 hold 1\n")
}

@Test func aRequestThatCannotBeWrittenIsSaidOnce() {
    // The guard is running but its request folder is not there.
    let rig = Rig(requestFolder: false)
    rig.session(100, "busy")
    rig.status()
    for second in stride(from: 0.0, through: 20, by: 1) { rig.tick(second) }
    #expect(rig.loop.state.phase == .asking)
    #expect(rig.log().components(separatedBy: "cannot write the request").count == 2)

    // The folder appears. The next due request lands in it.
    try? FileManager.default.createDirectory(atPath: rig.directory + "/request", withIntermediateDirectories: true)
    rig.tick(25)
    #expect(rig.request() == "v1 hold 1\n")
}

@Test func quittingReleasesTheRequest() {
    let rig = Rig()
    rig.session(100, "busy")
    rig.status()
    rig.tick(0)
    rig.loop.shutdown()
    #expect(rig.request() == "v1 release off\n")
}

@Test func quittingWithNothingAskedWritesNothing() {
    let rig = Rig()
    rig.tick(0)
    rig.loop.shutdown()
    #expect(rig.request() == nil)
}

// MARK: Sounds and messages

@Test func finishingWithTheLidShutIsHeardAndSent() {
    let rig = Rig()
    rig.preferences.recipient = "+40700000000"
    rig.preferences.messageOn = true
    rig.session(100, "busy")
    rig.status(.holding, lidClosed: true)
    rig.tick(0)
    rig.session(100, "idle")
    rig.status(.holding, lidClosed: true, at: 5)
    rig.tick(5)
    #expect(rig.sounds.played == [.tick, .finished])
    #expect(rig.messenger.sent.map(\.text) == ["lid-awake: Claude finished at 14:00. Mac is going to sleep. Battery 71%."])
    #expect(rig.messenger.sent.first?.recipient == "+40700000000")
    #expect(rig.log().contains("message handed to Messages"))
    #expect(!rig.log().contains("+40700000000"))
}

@Test func withoutARecipientNothingIsSent() {
    let rig = Rig()
    rig.preferences.messageOn = true
    rig.session(100, "busy")
    rig.status(.holding, lidClosed: true)
    rig.tick(0)
    rig.session(100, "idle")
    rig.status(.holding, lidClosed: true, at: 5)
    rig.tick(5)
    #expect(rig.sounds.played == [.tick, .finished])
    #expect(rig.messenger.sent.isEmpty)
}

@Test func aMessageThatCouldNotBeSentIsLogged() {
    let rig = Rig()
    rig.preferences.recipient = "+40700000000"
    rig.messenger.outcome = .timedOut
    rig.loop.send("lid-awake: test")
    #expect(rig.log().contains("message not sent (Messages did not answer in time): lid-awake: test"))
    rig.messenger.outcome = .failed("no account")
    rig.loop.send("lid-awake: test")
    #expect(rig.log().contains("message not sent (no error number): lid-awake: test"))
}

@Test func whatMessagesSaidAboutAFailureNeverReachesTheLog() {
    // AppleScript's errors quote the object they failed on, and that object is the recipient.
    let rig = Rig()
    rig.preferences.recipient = "+40700000000"
    rig.messenger.outcome = .failed(
        #"execution error: Messages got an error: Can’t get participant "+40700000000" of account id "A1B2". (-1728)"#)
    rig.loop.send("lid-awake: test")
    #expect(rig.log().contains("message not sent (error -1728): lid-awake: test"))
    #expect(!rig.log().contains("+40700000000"))
    #expect(!rig.log().contains("participant"))
}

@Test func untickedSoundsStaySilent() {
    let rig = Rig()
    rig.preferences.soundsOn = false
    rig.session(100, "busy")
    rig.status(.holding, lidClosed: true)
    rig.tick(0)
    #expect(rig.sounds.played.isEmpty)
}

// MARK: The summary

@Test func theSummaryIsPresentedRememberedAndNotRepeated() {
    let rig = Rig()
    rig.status(lastRun: later, at: 2_400)
    rig.tick(2_400)
    #expect(rig.shown.map(\.lines) == [["Lid shut 14:01 – 14:35. Awake 34 min.", "Stopped: too warm."]])
    #expect(rig.preferences.lastSummaryFor == later.endedAt)
    #expect(rig.preferences.lastRunLine == "34 min, stopped: too warm")
    #expect(rig.loop.menu.icon == .warning)

    rig.status(lastRun: later, at: 2_401)
    rig.tick(2_401)
    // A restarted app does not show it again either.
    rig.restart(now: testStart.addingTimeInterval(2_402))
    rig.status(lastRun: later, at: 2_403)
    rig.tick(2_403)
    #expect(rig.shown.count == 1)
}

@Test func aRunFromBeforeTheAppFirstStartedIsNotNews() {
    let rig = Rig()
    rig.status(lastRun: earlier)
    rig.tick(0)
    #expect(rig.shown.isEmpty)
    #expect(rig.preferences.lastRunLine == nil)
}

@Test func openingTheMenuClearsTheWarning() {
    let rig = Rig()
    rig.status(lastRun: later, at: 2_400)
    rig.tick(2_400)
    #expect(rig.loop.menu.icon == .warning)
    rig.loop.acknowledgeWarning(now: testStart.addingTimeInterval(2_401))
    #expect(rig.loop.menu.icon == .idle)
}

// MARK: Things that go wrong around it

@Test func aStatusFileThatIsNotAStatusCountsAsNoGuard() {
    let rig = Rig()
    write("{ this is not json", to: rig.statusPath)
    rig.session(100, "busy")
    for second in stride(from: 0.0, through: 16, by: 1) { rig.tick(second) }
    #expect(rig.request() == nil)
    #expect(rig.loop.menu == MenuModel(icon: .warning, headline: "The guard is not running"))
    #expect(rig.sounds.played.isEmpty)
}

@Test func aLongBusySessionWithoutCaffeinateIsLoggedOnce() {
    let rig = Rig()
    let since = Int((testStart.timeIntervalSince1970 - 700) * 1000)
    let started = Int((testStart.timeIntervalSince1970 - 57) * 1000)
    write(#"{"pid":100,"cwd":"/work/shop","startedAt":\#(started),"status":"busy","statusUpdatedAt":\#(since)}"#,
          to: rig.directory + "/sessions/100.json")
    rig.status()
    rig.tick(0)
    rig.tick(5)
    rig.tick(10)
    #expect(rig.log().components(separatedBy: "has said busy for ten minutes").count == 2)
    #expect(rig.request() == "v1 hold 1\n")
}
