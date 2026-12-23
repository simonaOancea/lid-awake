import Foundation
import Testing
@testable import LidAwakeCore

private let utc = TimeZone(identifier: "UTC")!
/// 2026-12-23 14:00:00 UTC.
private let t0 = Date(timeIntervalSince1970: 1_798_034_400)

private func sessions(working: Int = 0, waiting: [String] = []) -> Sessions {
    Sessions(working: (0..<working).map { Session(pid: Int32(100 + $0), name: "work\($0)") },
             waiting: waiting.enumerated().map { Session(pid: Int32(200 + $0.offset), name: $0.element) })
}

/// A status as the guard would have written it `age` seconds before `now`.
private func status(_ phase: Phase = .idle, lidClosed: Bool = false, reason: StopReason? = nil,
                    noticeEndsAt: Date? = nil, lastRun: RunRecord? = nil, lidShutSince: Date? = nil,
                    battery: Int = 71, now: Date = t0, age: TimeInterval = 1) -> Status {
    var state = GuardState()
    state.phase = phase
    state.reason = reason
    state.noticeEndsAt = noticeEndsAt
    state.lastRun = lastRun
    state.lidShutSince = lidShutSince
    let readings = Readings(request: .none, lidClosed: lidClosed, externalDisplay: false,
                            onCharger: false, batteryPercent: battery, heatLevel: 0)
    return Status(state: state, readings: readings, now: now.addingTimeInterval(-age))
}

private func readings(working: Int = 0, waiting: [String] = [], modeOn: Bool = true, ext: Bool = false,
                      status: Status? = status(), sounds: Bool = true, message: Bool = true) -> AppReadings {
    AppReadings(modeOn: modeOn, sessions: sessions(working: working, waiting: waiting), externalDisplay: ext,
                status: status, soundsOn: sounds, messageOn: message)
}

/// Runs the policy over a list of (seconds after t0, readings) and returns the last state and every effect.
private func play(_ steps: [(TimeInterval, AppReadings)],
                  from start: AppState = AppState()) -> (state: AppState, effects: [[AppEffect]]) {
    var state = start
    var all: [[AppEffect]] = []
    for (offset, reading) in steps {
        let (next, effects) = AppPolicy.step(state, reading, now: t0.addingTimeInterval(offset), timeZone: utc)
        state = next
        all.append(effects)
    }
    return (state, all)
}

private func requests(_ effects: [AppEffect]) -> [Request] {
    effects.compactMap { if case .write(let request) = $0 { return request } else { return nil } }
}

private func sounds(_ effects: [AppEffect]) -> [Sound] {
    effects.compactMap { if case .play(let sound) = $0 { return sound } else { return nil } }
}

private func messages(_ effects: [AppEffect]) -> [String] {
    effects.compactMap { if case .send(let text) = $0 { return text } else { return nil } }
}

private func summaries(_ effects: [AppEffect]) -> [Summary] {
    effects.compactMap { if case .show(let summary) = $0 { return summary } else { return nil } }
}

private func logs(_ effects: [AppEffect]) -> [String] {
    effects.compactMap { if case .log(let line) = $0 { return line } else { return nil } }
}

private let run = RunRecord(lidShutAt: t0.addingTimeInterval(-2_580), endedAt: t0.addingTimeInterval(-600),
                            reason: .finished, batteryAtShut: 78, batteryAtEnd: 71)

// MARK: The request. Spec 3.1 and 4.3.

@Test func aWorkingSessionAsksTheGuardToHold() {
    let (state, effects) = play([(0, readings(working: 2))])
    #expect(requests(effects[0]) == [.hold(count: 2, externalDisplay: false)])
    #expect(state.phase == .asking)
}

@Test func theHoldIsRewrittenEveryFiveSeconds() {
    let (_, effects) = play((0...10).map { (TimeInterval($0), readings(working: 1)) })
    let written = effects.map { requests($0).count }
    #expect(written == [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1])
}

@Test func aChangedCountOrDisplayIsWrittenAtOnce() {
    let (_, effects) = play([(0, readings(working: 1)), (1, readings(working: 2)), (2, readings(working: 2, ext: true))])
    #expect(requests(effects[1]) == [.hold(count: 2, externalDisplay: false)])
    #expect(requests(effects[2]) == [.hold(count: 2, externalDisplay: true)])
}

@Test func withNothingWorkingNothingIsAsked() {
    let (state, effects) = play([(0, readings()), (5, readings()), (10, readings())])
    #expect(effects.allSatisfy { requests($0).isEmpty })
    #expect(state.phase == .idle)
}

@Test func theRequestOutlivesTheWorkByOneMinuteThenIsReleasedOnce() {
    var steps: [(TimeInterval, AppReadings)] = [(0, readings(working: 1))]
    steps += stride(from: 5, through: 75, by: 5).map { (TimeInterval($0), readings()) }
    let (state, effects) = play(steps)
    let written = effects.flatMap(requests)
    // Held from 0 s to 60 s, the grace period starting at 5 s, then one release at 65 s.
    #expect(written.dropLast() == Array(repeating: .hold(count: 1, externalDisplay: false), count: 13))
    #expect(written.last == .release(reason: .finished, externalDisplay: false))
    #expect(requests(effects[13]) == [.release(reason: .finished, externalDisplay: false)])
    #expect(requests(effects[14]).isEmpty && requests(effects[15]).isEmpty)
    #expect(state.phase == .idle)
}

@Test func workThatResumesInsideTheGracePeriodCancelsTheRelease() {
    let (state, effects) = play([(0, readings(working: 1)), (5, readings()), (30, readings(working: 1)),
                                 (70, readings(working: 1))])
    #expect(effects.flatMap(requests).allSatisfy { $0 == .hold(count: 1, externalDisplay: false) })
    #expect(state.phase == .asking)
    #expect(state.graceEndsAt == nil)
}

@Test func aSessionWaitingForAnAnswerReleasesAsWaiting() {
    let (_, effects) = play([(0, readings(working: 1)), (5, readings(waiting: ["nothing-threw"])),
                             (65, readings(waiting: ["nothing-threw"]))])
    #expect(requests(effects[2]) == [.release(reason: .waiting, externalDisplay: false)])
}

@Test func theDisplayStateTravelsWithTheRelease() {
    let (_, effects) = play([(0, readings(working: 1, ext: true)), (5, readings(ext: true)), (65, readings(ext: true))])
    #expect(requests(effects[2]) == [.release(reason: .finished, externalDisplay: true)])
}

@Test func aGracePeriodThatOutlivedASleepStillEnds() {
    let (state, effects) = play([(0, readings(working: 1)), (5, readings()), (9_000, readings())])
    #expect(requests(effects[2]) == [.release(reason: .finished, externalDisplay: false)])
    #expect(state.phase == .idle)
}

@Test func theCountNeverLeavesWhatTheGuardAccepts() {
    let (_, effects) = play([(0, readings(working: 1_500))])
    #expect(requests(effects[0]) == [.hold(count: 999, externalDisplay: false)])
}

@Test func aClockSetBackDoesNotSilenceTheRequest() {
    let (_, effects) = play([(100, readings(working: 1, status: openAndIdle(100))), (40, readings(working: 1))])
    #expect(requests(effects[1]).count == 1)
}

// MARK: The mode. Spec 3.4.

@Test func switchingOffWhileAskingReleasesOnceAndThenSaysNothing() {
    let (state, effects) = play([(0, readings(working: 1)), (1, readings(working: 1, modeOn: false)),
                                 (6, readings(working: 1, modeOn: false)), (30, readings(working: 1, modeOn: false))])
    #expect(requests(effects[1]) == [.release(reason: .off, externalDisplay: false)])
    #expect(requests(effects[2]).isEmpty && requests(effects[3]).isEmpty)
    #expect(state.phase == .off)
}

@Test func switchingOffDuringTheGracePeriodReleasesToo() {
    let (_, effects) = play([(0, readings(working: 1)), (5, readings()), (6, readings(modeOn: false))])
    #expect(requests(effects[2]) == [.release(reason: .off, externalDisplay: false)])
}

@Test func offFromTheStartWritesNothing() {
    let (_, effects) = play([(0, readings(working: 3, modeOn: false)), (5, readings(working: 3, modeOn: false))])
    #expect(effects.allSatisfy { requests($0).isEmpty })
}

@Test func switchingBackOnAsksAgain() {
    let (state, effects) = play([(0, readings(working: 1, modeOn: false)), (1, readings(working: 1))])
    #expect(requests(effects[1]) == [.hold(count: 1, externalDisplay: false)])
    #expect(state.phase == .asking)
}

// MARK: Finished and waiting. Spec 5.3 and 5.4.

@Test func finishingWithTheLidShutPlaysTheToneAndSendsTheMessage() {
    let shut = status(.holding, lidClosed: true, lidShutSince: t0.addingTimeInterval(-2_575), now: t0.addingTimeInterval(5))
    let (state, effects) = play([(0, readings(working: 1, status: status(.holding, lidClosed: true))),
                                 (5, readings(status: shut))])
    #expect(sounds(effects[1]) == [.finished])
    #expect(messages(effects[1]) == ["lid-awake: Claude finished at 14:00 after 43 min. Mac is going to sleep. Battery 71%."])
    #expect(state.notes.finishedAt == t0.addingTimeInterval(5))
}

@Test func finishingWithTheLidOpenIsSilent() {
    let (_, effects) = play([(0, readings(working: 1, status: status(.holding))),
                             (5, readings(status: status(.holding, now: t0.addingTimeInterval(5))))])
    #expect(sounds(effects[1]).isEmpty)
    #expect(messages(effects[1]).isEmpty)
}

@Test func aSessionWaitingWithTheLidShutIsNamedInTheMessage() {
    let shut = status(.holding, lidClosed: true, now: t0.addingTimeInterval(5))
    let (state, effects) = play([(0, readings(working: 1, status: status(.holding, lidClosed: true))),
                                 (5, readings(waiting: ["nothing-threw"], status: shut))])
    #expect(sounds(effects[1]) == [.finished])
    #expect(messages(effects[1]) == ["lid-awake: Claude is waiting for your answer in nothing-threw. Mac sleeps in 1 min."])
    #expect(state.notes.waitingIn == "nothing-threw")
}

@Test func untickedSoundsAndMessagesAreNotProduced() {
    let shut = status(.holding, lidClosed: true, now: t0.addingTimeInterval(5))
    let (_, effects) = play([(0, readings(working: 1, status: status(.holding, lidClosed: true), sounds: false, message: false)),
                             (5, readings(status: shut, sounds: false, message: false)),
                             (20, readings(status: status(.holding, lidClosed: true, now: t0.addingTimeInterval(20)),
                                           sounds: false, message: false))])
    #expect(effects.allSatisfy { sounds($0).isEmpty && messages($0).isEmpty })
}

@Test func aLidClosedAtAnExternalDisplayCountsAsOpen() {
    let closed = status(.holding, lidClosed: true, lastRun: run, now: t0.addingTimeInterval(5))
    let (_, effects) = play([(0, readings(working: 1, ext: true, status: status(.holding, lidClosed: true))),
                             (5, readings(ext: true, status: closed))])
    #expect(sounds(effects[0]).isEmpty && sounds(effects[1]).isEmpty)
    #expect(messages(effects[1]).isEmpty)
    // The owner is at the display, so the summary of the earlier run is shown.
    #expect(summaries(effects[0] + effects[1]).count == 1)
}

// MARK: The tick. Spec 5.3.

@Test func theTickPlaysEveryTenSecondsWhileHeldWithTheLidShut() {
    let steps = (0...25).map { second -> (TimeInterval, AppReadings) in
        let now = t0.addingTimeInterval(TimeInterval(second))
        return (TimeInterval(second), readings(working: 1, status: status(.holding, lidClosed: true, now: now)))
    }
    let (_, effects) = play(steps)
    let ticks = effects.enumerated().filter { sounds($0.element) == [.tick] }.map(\.offset)
    #expect(ticks == [0, 10, 20])
}

@Test func thereIsNoTickWithTheLidOpenOrBeforeTheGuardHolds() {
    let (_, effects) = play([(0, readings(working: 1, status: status(.holding))),
                             (10, readings(working: 1, status: status(.idle, lidClosed: true, now: t0.addingTimeInterval(10))))])
    #expect(effects.allSatisfy { sounds($0).isEmpty })
}

@Test func theFallingToneReplacesTheTickOfItsMoment() {
    let (_, effects) = play([(0, readings(working: 1, status: status(.holding))),
                             (1, readings(status: status(.holding, lidClosed: true, now: t0.addingTimeInterval(1))))])
    #expect(sounds(effects[1]) == [.finished])
}

// MARK: Safety stops. Spec 3.2, 5.3 and 5.4.

@Test func aSafetyStopIsAnnouncedOnce() {
    let ends = t0.addingTimeInterval(15)
    func notice(_ second: TimeInterval) -> AppReadings {
        readings(working: 1, status: status(.notice, lidClosed: true, reason: .tooWarm, noticeEndsAt: ends,
                                            now: t0.addingTimeInterval(second)))
    }
    let (state, effects) = play([(0, notice(0)), (1, notice(1)), (6, notice(6))])
    #expect(sounds(effects[0]) == [.stop])
    #expect(messages(effects[0]) == ["lid-awake: stopped at 14:00, too warm. 1 session was still working."])
    #expect(sounds(effects[1]).isEmpty && messages(effects[1]).isEmpty)
    #expect(sounds(effects[2]).isEmpty && messages(effects[2]).isEmpty)
    #expect(state.notes.stillWorking == 1)
}

@Test func aSecondSafetyStopIsAnnouncedAgain() {
    func notice(_ second: TimeInterval, ends: TimeInterval) -> AppReadings {
        readings(working: 1, status: status(.notice, lidClosed: true, reason: .timeLimit,
                                            noticeEndsAt: t0.addingTimeInterval(ends), now: t0.addingTimeInterval(second)))
    }
    let (_, effects) = play([(0, notice(0, ends: 15)), (500, notice(500, ends: 515))])
    #expect(sounds(effects[0]) == [.stop] && sounds(effects[1]) == [.stop])
}

// MARK: The summary. Spec 5.2.

@Test func theSummaryIsShownOnceWhenTheLidIsOpen() {
    let (state, effects) = play([(0, readings(status: status(lastRun: run))),
                                 (1, readings(status: status(lastRun: run, now: t0.addingTimeInterval(1))))])
    #expect(summaries(effects[0]).map(\.menuLine) == ["33 min, Claude finished"])
    #expect(summaries(effects[1]).isEmpty)
    #expect(state.lastSummaryFor == run.endedAt)
    #expect(state.warning == false)
}

@Test func theSummaryWaitsForTheLidToOpen() {
    let (_, effects) = play([(0, readings(status: status(lidClosed: true, lastRun: run))),
                             (1, readings(status: status(lastRun: run, now: t0.addingTimeInterval(1))))])
    #expect(summaries(effects[0]).isEmpty)
    #expect(summaries(effects[1]).count == 1)
}

@Test func aRunAlreadyShownIsNotShownAgain() {
    var start = AppState()
    start.lastSummaryFor = run.endedAt
    let (_, effects) = play([(0, readings(status: status(lastRun: run)))], from: start)
    #expect(summaries(effects[0]).isEmpty)
}

@Test func theSummaryCarriesWhenTheWorkFinished() {
    // Work stops at 5 s with the lid shut, the release goes out at 65 s, the lid opens at 600 s.
    let ended = RunRecord(lidShutAt: t0.addingTimeInterval(-60), endedAt: t0.addingTimeInterval(66),
                          reason: .finished, batteryAtShut: 78, batteryAtEnd: 77)
    func shut(_ second: TimeInterval) -> Status { status(.holding, lidClosed: true, now: t0.addingTimeInterval(second)) }
    let (state, effects) = play([(0, readings(working: 1, status: shut(0))), (5, readings(status: shut(5))),
                                 (65, readings(status: shut(65))),
                                 (600, readings(status: status(lastRun: ended, now: t0.addingTimeInterval(600))))])
    #expect(summaries(effects[3]).first?.lines == ["Lid shut 13:59 – 14:01. Awake 2 min.",
                                                   "Claude finished at 14:00. Battery 78% → 77%."])
    // The notes belong to that run only.
    #expect(state.notes == RunNotes())
}

@Test func aSafetyStopSummaryRaisesTheWarning() {
    let stopped = RunRecord(lidShutAt: t0.addingTimeInterval(-2_040), endedAt: t0, reason: .tooWarm,
                            batteryAtShut: 78, batteryAtEnd: 70)
    var start = AppState()
    start.notes.stillWorking = 1
    let (state, effects) = play([(60, readings(working: 1, status: status(lastRun: stopped, now: t0.addingTimeInterval(60))))],
                                from: start)
    #expect(summaries(effects[0]).first?.lines[1] == "Stopped: too warm. 1 session was still working.")
    #expect(state.warning)
}

@Test func openingTheLidEarlyCountsWhatIsWorkingNow() {
    let opened = RunRecord(lidShutAt: t0.addingTimeInterval(-300), endedAt: t0, reason: .lidOpened,
                           batteryAtShut: 78, batteryAtEnd: 77)
    let (_, effects) = play([(1, readings(working: 2, status: status(.holding, lastRun: opened, now: t0.addingTimeInterval(1))))])
    #expect(summaries(effects[0]).first?.lines[1] == "You opened the lid. 2 sessions were still working. Battery 78% → 77%.")
}

// MARK: A lid that is already shut. Spec 3.1: a hold never starts with the lid shut.

/// What the guard writes at `second`: idle, the lid shut.
private func shutAndIdle(_ second: TimeInterval) -> Status {
    status(.idle, lidClosed: true, now: t0.addingTimeInterval(second), age: 0)
}

/// What the guard writes at `second`: idle, the lid open.
private func openAndIdle(_ second: TimeInterval) -> Status {
    status(.idle, now: t0.addingTimeInterval(second), age: 0)
}

@Test func workThatBeginsWithTheLidAlreadyShutIsNotHeld() {
    let steps = (0...12).map { (TimeInterval($0), readings(working: 1, status: shutAndIdle(TimeInterval($0)))) }
    let (state, effects) = play(steps)
    #expect(effects.allSatisfy { requests($0).isEmpty })
    #expect(state.phase == .idle)
}

@Test func theRefusalIsLoggedOnceForAsLongAsItLasts() {
    let steps = (0...12).map { (TimeInterval($0), readings(working: 2, status: shutAndIdle(TimeInterval($0)))) }
    let (_, effects) = play(steps)
    #expect(effects.flatMap(logs) == ["not holding: work began with the lid already shut working=2"])
}

@Test func aSecondRefusalIsLoggedAgain() {
    let (_, effects) = play([(0, readings(working: 1, status: shutAndIdle(0))), (1, readings(status: shutAndIdle(1))),
                             (2, readings(working: 1, status: shutAndIdle(2)))])
    #expect(effects.flatMap(logs).count == 2)
}

@Test func openingTheLidLetsTheWorkBeHeld() {
    let (state, effects) = play([(0, readings(working: 1, status: shutAndIdle(0))),
                                 (1, readings(working: 1, status: openAndIdle(1)))])
    #expect(requests(effects[0]).isEmpty)
    #expect(requests(effects[1]) == [.hold(count: 1, externalDisplay: false)])
    #expect(state.phase == .asking)
}

@Test func aHoldThatBeganWithTheLidOpenGoesOnWhenItShuts() {
    // At 5 s the lid is shut and the guard has not even answered yet. The request is already out, so it stays.
    let held = status(.holding, lidClosed: true, now: t0.addingTimeInterval(10))
    let (state, effects) = play([(0, readings(working: 1)), (5, readings(working: 1, status: shutAndIdle(5))),
                                 (10, readings(working: 1, status: held))])
    #expect(effects.flatMap(requests) == Array(repeating: .hold(count: 1, externalDisplay: false), count: 3))
    #expect(state.phase == .asking)
}

@Test func workThatResumesInTheGracePeriodIsStillHeldWithTheLidShut() {
    func held(_ second: TimeInterval) -> Status { status(.holding, lidClosed: true, now: t0.addingTimeInterval(second)) }
    let (state, effects) = play([(0, readings(working: 1)), (5, readings(status: held(5))),
                                 (30, readings(working: 1, status: held(30)))])
    #expect(requests(effects[2]) == [.hold(count: 1, externalDisplay: false)])
    #expect(state.phase == .asking)
}

@Test func aRestartedAppGoesOnWithAHoldTheGuardStillHas() {
    // The app was killed with the lid shut and started again. The guard is still holding: that hold is kept.
    let (state, effects) = play([(0, readings(working: 1, status: status(.holding, lidClosed: true)))])
    #expect(requests(effects[0]) == [.hold(count: 1, externalDisplay: false)])
    #expect(state.phase == .asking)
}

@Test func aLidShutAtAnExternalDisplayDoesNotStopAHoldFromStarting() {
    let (state, effects) = play([(0, readings(working: 1, ext: true, status: shutAndIdle(0)))])
    #expect(requests(effects[0]) == [.hold(count: 1, externalDisplay: true)])
    #expect(state.phase == .asking)
}

@Test func afterASleepWhatTheGuardWroteBeforeItStartsNothing() {
    // Awake at 0 s and 1 s, asleep until 9 s. The status on disk was written at 1 s, with the lid still open.
    let before = openAndIdle(1)
    let (state, effects) = play([(0, readings()), (1, readings(status: before)),
                                 (9, readings(working: 1, status: before)), (10, readings(working: 1, status: before)),
                                 (11, readings(working: 1, status: shutAndIdle(11)))])
    #expect(effects.allSatisfy { requests($0).isEmpty })
    #expect(state.phase == .idle)
}

@Test func afterASleepAHoldTheGuardReportedBeforeItIsNotTakenUp() {
    // The guard still said "holding" at 1 s, then released and let the Mac sleep.
    let before = status(.holding, lidClosed: true, now: t0.addingTimeInterval(1), age: 0)
    let (state, effects) = play([(0, readings()), (1, readings(status: before)), (9, readings(working: 1, status: before))])
    #expect(effects.allSatisfy { requests($0).isEmpty })
    #expect(state.phase == .idle)
}

@Test func afterASleepTheFirstNewStatusWithTheLidOpenStartsTheHold() {
    let before = openAndIdle(1)
    let (_, effects) = play([(0, readings()), (1, readings(status: before)), (9, readings(working: 1, status: before)),
                             (10, readings(working: 1, status: openAndIdle(10)))])
    #expect(requests(effects[2]).isEmpty)
    #expect(requests(effects[3]) == [.hold(count: 1, externalDisplay: false)])
}

@Test func aClockSetBackCountsAsASilenceToo() {
    let (_, effects) = play([(100, readings(status: openAndIdle(100))), (40, readings(working: 1, status: openAndIdle(39))),
                             (41, readings(working: 1, status: openAndIdle(41)))])
    #expect(requests(effects[1]).isEmpty)
    #expect(requests(effects[2]).count == 1)
}

// MARK: A guard that is not there

@Test func withoutAStatusNothingIsAskedPlayedSentOrShown() {
    // Without the guard nobody can say where the lid is, and nobody would act on the request.
    let (state, effects) = play([(0, readings(working: 1, status: nil)), (5, readings(status: nil))])
    #expect(effects.allSatisfy { requests($0).isEmpty })
    #expect(effects.allSatisfy { sounds($0).isEmpty && messages($0).isEmpty && summaries($0).isEmpty })
    #expect(state.phase == .idle)
}

@Test func anOldStatusIsNotBelieved() {
    let old = status(.holding, lidClosed: true, lastRun: run, age: 21)
    let (_, effects) = play([(0, readings(working: 1, status: old))])
    #expect(sounds(effects[0]).isEmpty && summaries(effects[0]).isEmpty)
    #expect(AppPolicy.fresh(old, now: t0) == nil)
    #expect(AppPolicy.fresh(status(age: 20), now: t0) != nil)
}

// MARK: The menu. Spec 5.1.

private func menu(_ steps: [(TimeInterval, AppReadings)], from start: AppState = AppState()) -> MenuModel {
    let (state, _) = play(steps, from: start)
    let last = steps[steps.count - 1]
    return AppPolicy.menu(state, last.1, now: t0.addingTimeInterval(last.0))
}

@Test func offIsDim() {
    #expect(menu([(0, readings(working: 2, modeOn: false))]) == MenuModel(icon: .off, headline: "Off"))
}

@Test func onWithNothingWorkingIsPlain() {
    #expect(menu([(0, readings())]) == MenuModel(icon: .idle, headline: "On: nothing is working"))
}

@Test func holdingShowsTheNumberOfWorkingSessions() {
    #expect(menu([(0, readings(working: 2, status: status(.holding)))])
            == MenuModel(icon: .holding(2), headline: "Awake: 2 sessions working"))
}

@Test func holdingWithTheLidClosedAtADisplaySaysTheLimitsAreOff() {
    // The guard treats a closed lid at an external display as open: no time limit, no heat stop.
    #expect(menu([(0, readings(working: 1, ext: true, status: status(.holding, lidClosed: true)))])
            == MenuModel(icon: .holding(1), headline: "Awake at a display: time and heat limits are off"))
    // With the lid open those limits do not apply anyway, so the usual line stays.
    #expect(menu([(0, readings(working: 1, ext: true, status: status(.holding)))]).headline
            == "Awake: 1 session working")
}

@Test func workThatIsNotHeldIsStillCounted() {
    // After a wake the app waits for the guard's first new status before it asks. The work is shown meanwhile.
    let before = openAndIdle(1)
    #expect(menu([(0, readings()), (1, readings(status: before)), (9, readings(working: 1, status: before))])
            == MenuModel(icon: .idle, headline: "1 session working"))
}

@Test func askingBeforeTheGuardAnswersDoesNotClaimToHold() {
    #expect(menu([(0, readings(working: 1, status: status(.idle)))])
            == MenuModel(icon: .idle, headline: "1 session working"))
}

@Test func aLowBatteryThatBlocksTheHoldIsSaid() {
    #expect(menu([(0, readings(working: 1, status: status(.idle, reason: .batteryLow)))])
            == MenuModel(icon: .warning, headline: "Battery low: not holding the Mac awake"))
}

@Test func theGracePeriodCountsDown() {
    let model = menu([(0, readings(working: 1, status: status(.holding))),
                      (5, readings(status: status(.holding, now: t0.addingTimeInterval(5)))),
                      (25, readings(status: status(.holding, now: t0.addingTimeInterval(25))))])
    #expect(model == MenuModel(icon: .holding(0), headline: "Claude finished: releasing in 40 s"))
}

@Test func aMissingGuardIsReportedAfterAMoment() {
    let steps = [0.0, 5, 10, 16].map { ($0, readings(working: 1, status: nil)) }
    #expect(menu(Array(steps.prefix(3))) == MenuModel(icon: .idle, headline: "1 session working"))
    #expect(menu(steps) == MenuModel(icon: .warning, headline: "The guard is not running"))
}

@Test func afterAWakeTheGuardIsNotReportedMissingAtOnce() {
    // The status on disk is hours old for the first seconds after a wake.
    let old = status(.idle, lidClosed: true, age: 7_000)
    var steps: [(TimeInterval, AppReadings)] = [(0, readings()), (1, readings())]
    steps.append((7_200, readings(status: old)))
    #expect(menu(steps) == MenuModel(icon: .idle, headline: "On: nothing is working"))
    steps += [7_205.0, 7_210, 7_215, 7_216].map { ($0, readings(status: old)) }
    #expect(menu(steps).headline == "The guard is not running")
}

@Test func aSafetyStopKeepsTheWarningUntilItIsAcknowledged() {
    var start = AppState()
    start.warning = true
    let steps = [(0.0, readings())]
    #expect(menu(steps, from: start) == MenuModel(icon: .warning, headline: "On: nothing is working"))
    start.warning = false
    #expect(menu(steps, from: start).icon == .idle)
}

@Test func aStoppedGuardIsShownAsStopped() {
    #expect(menu([(0, readings(working: 1, status: status(.stopped, lidClosed: true, reason: .timeLimit)))])
            == MenuModel(icon: .warning, headline: "Stopped: time limit"))
}
