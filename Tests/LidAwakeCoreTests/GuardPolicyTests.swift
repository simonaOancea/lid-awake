import Foundation
import Testing
@testable import LidAwakeCore

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
private let hold = Request.hold(count: 1, externalDisplay: false)

private func readings(_ request: Request = hold, lidClosed: Bool = false, externalDisplay: Bool = false,
                      onCharger: Bool = false, battery: Int = 80, heat: Int = 0) -> Readings {
    Readings(request: request, lidClosed: lidClosed, externalDisplay: externalDisplay,
             onCharger: onCharger, batteryPercent: battery, heatLevel: heat)
}

/// A guard that is already holding. With `lidShutFor`, the lid closed that many seconds before `t0`.
private func holding(lidShutFor seconds: TimeInterval? = nil, batteryAtShut: Int = 80) -> GuardState {
    var state = GuardState()
    state.phase = .holding
    if let seconds {
        state.lidShutSince = t0.addingTimeInterval(-seconds)
        state.batteryAtShut = batteryAtShut
    }
    return state
}

// MARK: Turning the switch on

@Test func aHoldRequestTurnsTheSwitchOn() {
    let (state, actions) = GuardPolicy.step(GuardState(), readings(), now: t0)
    #expect(state.phase == .holding)
    #expect(actions == [.switchOn])
}

@Test func withoutARequestNothingHappens() {
    let (state, actions) = GuardPolicy.step(GuardState(), readings(.none), now: t0)
    #expect(state.phase == .idle)
    #expect(state.reason == nil)
    #expect(actions.isEmpty)
}

@Test func aReleaseWhileIdleDoesNothing() {
    let (state, actions) = GuardPolicy.step(GuardState(), readings(.release(reason: .finished, externalDisplay: false)), now: t0)
    #expect(state.phase == .idle)
    #expect(actions.isEmpty)
}

@Test func lowBatteryBlocksTheSwitchAndSaysWhy() {
    let (state, actions) = GuardPolicy.step(GuardState(), readings(battery: 20), now: t0)
    #expect(state.phase == .idle)
    #expect(state.reason == .batteryLow)
    #expect(actions.isEmpty)
}

@Test func lowBatteryDoesNotBlockOnTheCharger() {
    let (state, actions) = GuardPolicy.step(GuardState(), readings(onCharger: true, battery: 5), now: t0)
    #expect(state.phase == .holding)
    #expect(actions == [.switchOn])
}

@Test func batteryJustAboveTheFloorIsAllowed() {
    let (state, _) = GuardPolicy.step(GuardState(), readings(battery: 21), now: t0)
    #expect(state.phase == .holding)
}

@Test func holdingWithTheLidOpenChangesNothing() {
    let (state, actions) = GuardPolicy.step(holding(), readings(heat: 3), now: t0)
    #expect(state.phase == .holding)
    #expect(actions.isEmpty)
}

// MARK: Normal endings

@Test func aReleaseWithTheLidOpenOnlyTurnsTheSwitchOff() {
    let (state, actions) = GuardPolicy.step(holding(), readings(.release(reason: .finished, externalDisplay: false)), now: t0)
    #expect(state.phase == .idle)
    #expect(actions == [.switchOff])
    #expect(state.lastRun == nil)
}

@Test func aReleaseWithTheLidShutSleepsTheMacAndRecordsTheRun() {
    let request = Request.release(reason: .waiting, externalDisplay: false)
    let (state, actions) = GuardPolicy.step(holding(lidShutFor: 600, batteryAtShut: 78),
                                            readings(request, lidClosed: true, battery: 71), now: t0)
    #expect(state.phase == .idle)
    #expect(actions == [.switchOff, .sleepNow])
    #expect(state.lastRun == RunRecord(lidShutAt: t0.addingTimeInterval(-600), endedAt: t0, reason: .waiting,
                                       batteryAtShut: 78, batteryAtEnd: 71))
}

@Test func eachReleaseReasonIsRecordedAsItself() {
    for (release, expected) in [(ReleaseReason.finished, StopReason.finished), (.waiting, .waiting), (.off, .off)] {
        let (state, _) = GuardPolicy.step(holding(lidShutFor: 60),
                                          readings(.release(reason: release, externalDisplay: false), lidClosed: true), now: t0)
        #expect(state.lastRun?.reason == expected)
    }
}

@Test func aSilentAppWithTheLidShutIsAToolProblem() {
    let (state, actions) = GuardPolicy.step(holding(lidShutFor: 60), readings(.none, lidClosed: true), now: t0)
    #expect(state.phase == .idle)
    #expect(actions == [.switchOff, .sleepNow])
    #expect(state.lastRun?.reason == .toolProblem)
}

@Test func aSilentAppWithTheLidOpenOnlyTurnsTheSwitchOff() {
    let (state, actions) = GuardPolicy.step(holding(), readings(.none), now: t0)
    #expect(state.phase == .idle)
    #expect(actions == [.switchOff])
    #expect(state.lastRun == nil)
}

// MARK: The lid

@Test func closingTheLidStartsTheRunClock() {
    let (state, actions) = GuardPolicy.step(holding(), readings(lidClosed: true, battery: 64), now: t0)
    #expect(state.phase == .holding)
    #expect(state.lidShutSince == t0)
    #expect(state.batteryAtShut == 64)
    #expect(actions.isEmpty)
}

@Test func theRunClockKeepsItsStartOnLaterTicks() {
    let (state, _) = GuardPolicy.step(holding(lidShutFor: 300), readings(lidClosed: true), now: t0)
    #expect(state.lidShutSince == t0.addingTimeInterval(-300))
}

@Test func openingTheLidWhileHoldingEndsTheRunAndKeepsHolding() {
    let (state, actions) = GuardPolicy.step(holding(lidShutFor: 300, batteryAtShut: 90), readings(battery: 88), now: t0)
    #expect(state.phase == .holding)
    #expect(actions.isEmpty)
    #expect(state.lidShutSince == nil)
    #expect(state.lastRun == RunRecord(lidShutAt: t0.addingTimeInterval(-300), endedAt: t0, reason: .lidOpened,
                                       batteryAtShut: 90, batteryAtEnd: 88))
}

// MARK: Safety stops

@Test func lowBatteryWithTheLidShutStartsTheNotice() {
    let (state, actions) = GuardPolicy.step(holding(lidShutFor: 60), readings(lidClosed: true, battery: 20), now: t0)
    #expect(state.phase == .notice)
    #expect(state.reason == .batteryLow)
    #expect(state.noticeEndsAt == t0.addingTimeInterval(15))
    #expect(actions.isEmpty)
    #expect(state.switchOn)
}

@Test func lowBatteryWithTheLidOpenTurnsTheSwitchOffWithoutALatch() {
    let (state, actions) = GuardPolicy.step(holding(), readings(battery: 19), now: t0)
    #expect(state.phase == .idle)
    #expect(state.reason == .batteryLow)
    #expect(actions == [.switchOff])
}

@Test func seriousHeatStopsAtOnceOnTheCharger() {
    let (state, _) = GuardPolicy.step(holding(lidShutFor: 60), readings(lidClosed: true, onCharger: true, heat: 2), now: t0)
    #expect(state.phase == .notice)
    #expect(state.reason == .tooWarm)
}

@Test func seriousHeatStopsAtOnceOnBattery() {
    let (state, _) = GuardPolicy.step(holding(lidShutFor: 60), readings(lidClosed: true, heat: 3), now: t0)
    #expect(state.phase == .notice)
    #expect(state.reason == .tooWarm)
}

@Test func fairHeatOnBatteryStopsOnlyAfterTheWindow() {
    var state = holding(lidShutFor: 60)
    (state, _) = GuardPolicy.step(state, readings(lidClosed: true, heat: 1), now: t0)
    #expect(state.phase == .holding)
    #expect(state.heatSince == t0)
    (state, _) = GuardPolicy.step(state, readings(lidClosed: true, heat: 1), now: t0.addingTimeInterval(179))
    #expect(state.phase == .holding)
    (state, _) = GuardPolicy.step(state, readings(lidClosed: true, heat: 1), now: t0.addingTimeInterval(180))
    #expect(state.phase == .notice)
    #expect(state.reason == .tooWarm)
}

@Test func aCoolTickRestartsTheHeatWindow() {
    var state = holding(lidShutFor: 60)
    (state, _) = GuardPolicy.step(state, readings(lidClosed: true, heat: 1), now: t0)
    (state, _) = GuardPolicy.step(state, readings(lidClosed: true, heat: 0), now: t0.addingTimeInterval(100))
    #expect(state.heatSince == nil)
    (state, _) = GuardPolicy.step(state, readings(lidClosed: true, heat: 1), now: t0.addingTimeInterval(105))
    (state, _) = GuardPolicy.step(state, readings(lidClosed: true, heat: 1), now: t0.addingTimeInterval(200))
    #expect(state.phase == .holding)
}

@Test func fairHeatOnTheChargerNeverStops() {
    var state = holding(lidShutFor: 60)
    (state, _) = GuardPolicy.step(state, readings(lidClosed: true, onCharger: true, heat: 1), now: t0)
    (state, _) = GuardPolicy.step(state, readings(lidClosed: true, onCharger: true, heat: 1), now: t0.addingTimeInterval(3000))
    #expect(state.phase == .holding)
    #expect(state.heatSince == nil)
}

@Test func theHeatWindowStartsNoEarlierThanTheLidClosing() {
    var state = holding()
    (state, _) = GuardPolicy.step(state, readings(heat: 1), now: t0)
    #expect(state.heatSince == nil)
    (state, _) = GuardPolicy.step(state, readings(lidClosed: true, heat: 1), now: t0.addingTimeInterval(600))
    #expect(state.heatSince == t0.addingTimeInterval(600))
    #expect(state.phase == .holding)
}

@Test func theTimeLimitStopsALongRun() {
    var (state, _) = GuardPolicy.step(holding(lidShutFor: 7199), readings(lidClosed: true), now: t0)
    #expect(state.phase == .holding)
    (state, _) = GuardPolicy.step(holding(lidShutFor: 7200), readings(lidClosed: true), now: t0)
    #expect(state.phase == .notice)
    #expect(state.reason == .timeLimit)
}

@Test func theTimeLimitAppliesOnTheChargerToo() {
    let (state, _) = GuardPolicy.step(holding(lidShutFor: 7200), readings(lidClosed: true, onCharger: true), now: t0)
    #expect(state.reason == .timeLimit)
}

@Test func customLimitsAreHonoured() {
    var limits = Limits()
    limits.timeLimit = 120
    limits.batteryFloorPercent = 50
    let (timed, _) = GuardPolicy.step(holding(lidShutFor: 120), readings(lidClosed: true), now: t0, limits: limits)
    #expect(timed.reason == .timeLimit)
    let (blocked, _) = GuardPolicy.step(GuardState(), readings(battery: 50), now: t0, limits: limits)
    #expect(blocked.reason == .batteryLow)
}

// MARK: Notice and latch

private func inNotice(_ reason: StopReason = .tooWarm) -> GuardState {
    var state = holding(lidShutFor: 600, batteryAtShut: 80)
    state.phase = .notice
    state.reason = reason
    state.noticeEndsAt = t0.addingTimeInterval(15)
    return state
}

@Test func duringTheNoticeTheSwitchStaysOn() {
    let (state, actions) = GuardPolicy.step(inNotice(), readings(lidClosed: true), now: t0.addingTimeInterval(14))
    #expect(state.phase == .notice)
    #expect(actions.isEmpty)
}

@Test func afterTheNoticeTheMacSleepsAndTheGuardLatches() {
    let (state, actions) = GuardPolicy.step(inNotice(.batteryLow), readings(lidClosed: true, battery: 19), now: t0.addingTimeInterval(15))
    #expect(state.phase == .stopped)
    #expect(state.reason == .batteryLow)
    #expect(actions == [.switchOff, .sleepNow])
    #expect(state.lastRun?.reason == .batteryLow)
    #expect(state.lastRun?.batteryAtShut == 80)
    #expect(state.lastRun?.batteryAtEnd == 19)
}

@Test func aNoticeThatOutlivedASleepStillEnds() {
    // The Mac can be asleep for hours between two ticks.
    let (state, actions) = GuardPolicy.step(inNotice(), readings(lidClosed: true), now: t0.addingTimeInterval(20_000))
    #expect(state.phase == .stopped)
    #expect(actions == [.switchOff, .sleepNow])
}

@Test func theNoticeEndsEvenIfTheAppGoesSilent() {
    let (state, actions) = GuardPolicy.step(inNotice(), readings(.none, lidClosed: true), now: t0.addingTimeInterval(15))
    #expect(state.phase == .stopped)
    #expect(actions == [.switchOff, .sleepNow])
}

@Test func openingTheLidCancelsTheNotice() {
    let (state, actions) = GuardPolicy.step(inNotice(), readings(), now: t0.addingTimeInterval(5))
    #expect(state.phase == .holding)
    #expect(state.reason == nil)
    #expect(state.noticeEndsAt == nil)
    #expect(actions.isEmpty)
    #expect(state.lastRun?.reason == .lidOpened)
}

private func stopped(_ reason: StopReason = .tooWarm) -> GuardState {
    var state = GuardState()
    state.phase = .stopped
    state.reason = reason
    state.lidShutSince = t0.addingTimeInterval(-600)
    state.batteryAtShut = 80
    return state
}

@Test func aStoppedGuardStaysStoppedWhileTheLidIsShut() {
    let (state, actions) = GuardPolicy.step(stopped(.batteryLow), readings(lidClosed: true, onCharger: true, battery: 100), now: t0)
    #expect(state.phase == .stopped)
    #expect(state.reason == .batteryLow)
    #expect(actions.isEmpty)
}

@Test func openingTheLidClearsTheLatchAndHoldsAgainAtOnce() {
    let (state, actions) = GuardPolicy.step(stopped(), readings(), now: t0)
    #expect(state.phase == .holding)
    #expect(state.reason == nil)
    #expect(actions == [.switchOn])
}

@Test func openingTheLidWithNoRequestReturnsToIdle() {
    let (state, actions) = GuardPolicy.step(stopped(), readings(.none), now: t0)
    #expect(state.phase == .idle)
    #expect(state.reason == nil)
    #expect(actions.isEmpty)
}

// MARK: External display

@Test func withAnExternalDisplayTheLidShutRulesDoNotApply() {
    let (state, actions) = GuardPolicy.step(holding(),
                                            readings(.hold(count: 1, externalDisplay: true), lidClosed: true, externalDisplay: true, heat: 3),
                                            now: t0)
    #expect(state.phase == .holding)
    #expect(state.lidShutSince == nil)
    #expect(actions.isEmpty)
}

@Test func withAnExternalDisplayAReleaseNeverSleepsTheMac() {
    let (state, actions) = GuardPolicy.step(holding(),
                                            readings(.release(reason: .finished, externalDisplay: true), lidClosed: true, externalDisplay: true),
                                            now: t0)
    #expect(state.phase == .idle)
    #expect(actions == [.switchOff])
    #expect(state.lastRun == nil)
}

// MARK: Odd clocks

@Test func aClockThatJumpsBackwardsDoesNotStopOrCrash() {
    var state = holding()
    state.lidShutSince = t0.addingTimeInterval(3600)
    state.batteryAtShut = 80
    let (next, actions) = GuardPolicy.step(state, readings(lidClosed: true), now: t0)
    #expect(next.phase == .holding)
    #expect(actions.isEmpty)
}

// MARK: A sleep that is owed

private let released = Request.release(reason: .finished, externalDisplay: false)

@Test func afterASafetyStopTheGuardKeepsAskingForSleepWhileTheLidStaysShut() {
    let stop = GuardPolicy.step(inNotice(), readings(lidClosed: true), now: t0.addingTimeInterval(15))
    #expect(stop.actions == [.switchOff, .sleepNow])
    #expect(stop.state.sleepOwed)
    let second = GuardPolicy.step(stop.state, readings(lidClosed: true), now: t0.addingTimeInterval(20))
    #expect(second.state.phase == .stopped)
    #expect(second.actions == [.sleepNow])
    let third = GuardPolicy.step(second.state, readings(lidClosed: true), now: t0.addingTimeInterval(25))
    #expect(third.actions == [.sleepNow])
}

@Test func afterANormalEndTheGuardKeepsAskingForSleepWhileTheLidStaysShut() {
    let end = GuardPolicy.step(holding(lidShutFor: 60), readings(released, lidClosed: true), now: t0)
    #expect(end.actions == [.switchOff, .sleepNow])
    let second = GuardPolicy.step(end.state, readings(released, lidClosed: true), now: t0.addingTimeInterval(5))
    #expect(second.state.phase == .idle)
    #expect(second.actions == [.sleepNow])
    let third = GuardPolicy.step(second.state, readings(.none, lidClosed: true), now: t0.addingTimeInterval(10))
    #expect(third.actions == [.sleepNow])
}

@Test func anOwedSleepIsSettledOnceTheMacHasSlept() {
    let stop = GuardPolicy.step(inNotice(), readings(lidClosed: true), now: t0.addingTimeInterval(15))
    // The next tick comes after a long silence: the Mac was asleep in between.
    let woke = GuardPolicy.step(stop.state, readings(lidClosed: true), now: t0.addingTimeInterval(15 + 31))
    #expect(woke.actions.isEmpty)
    #expect(!woke.state.sleepOwed)
    #expect(woke.state.phase == .stopped)
}

@Test func anOwedSleepIsDroppedWhenTheLidOpens() {
    let end = GuardPolicy.step(holding(lidShutFor: 60), readings(released, lidClosed: true), now: t0)
    #expect(end.state.sleepOwed)
    let opened = GuardPolicy.step(end.state, readings(.none), now: t0.addingTimeInterval(5))
    #expect(opened.actions.isEmpty)
    #expect(!opened.state.sleepOwed)
}

@Test func holdingAgainCancelsAnOwedSleep() {
    let end = GuardPolicy.step(holding(lidShutFor: 60), readings(released, lidClosed: true), now: t0)
    #expect(end.state.sleepOwed)
    let again = GuardPolicy.step(end.state, readings(lidClosed: true), now: t0.addingTimeInterval(5))
    #expect(again.state.phase == .holding)
    #expect(again.actions == [.switchOn])
    #expect(!again.state.sleepOwed)
}

@Test func aShutLidAloneNeverMakesTheGuardAskForSleep() {
    // No run ended, so nothing is owed: a Mac used with its lid shut is left alone.
    let first = GuardPolicy.step(GuardState(), readings(.none, lidClosed: true), now: t0)
    #expect(first.actions.isEmpty)
    let second = GuardPolicy.step(first.state, readings(.none, lidClosed: true), now: t0.addingTimeInterval(5))
    #expect(second.actions.isEmpty)
    #expect(!second.state.sleepOwed)
}

@Test func aReleaseWithTheLidOpenOwesNoSleep() {
    let end = GuardPolicy.step(holding(), readings(released), now: t0)
    #expect(!end.state.sleepOwed)
    let next = GuardPolicy.step(end.state, readings(released, lidClosed: true), now: t0.addingTimeInterval(5))
    #expect(next.actions.isEmpty)
}
