import Foundation
import Testing
@testable import LidAwakeCore

@Test func limitsDefaultToTheSpecValues() {
    let limits = Limits()
    #expect(limits.batteryFloorPercent == 20)
    #expect(limits.heatImmediateLevel == 2)
    #expect(limits.heatOnBatteryLevel == 1)
    #expect(limits.heatOnBatteryWindow == 180)
    #expect(limits.timeLimit == 7200)
    #expect(limits.requestTimeout == 30)
    #expect(limits.noticePeriod == 15)
}

@Test func lidCountsAsShutOnlyWithoutAnExternalDisplay() {
    var readings = Readings(request: .none, lidClosed: true, externalDisplay: false,
                            onCharger: false, batteryPercent: 80, heatLevel: 0)
    #expect(readings.lidShut)
    readings.externalDisplay = true
    #expect(!readings.lidShut)
    readings.lidClosed = false
    #expect(!readings.lidShut)
}

@Test func switchIsOnWhileHoldingAndDuringTheNotice() {
    var state = GuardState()
    #expect(!state.switchOn)
    state.phase = .holding
    #expect(state.switchOn)
    state.phase = .notice
    #expect(state.switchOn)
    state.phase = .stopped
    #expect(!state.switchOn)
}

@Test func requestCarriesTheDisplayStateOnlyWhenThereIsARequest() {
    #expect(Request.hold(count: 1, externalDisplay: true).externalDisplay == true)
    #expect(Request.release(reason: .finished, externalDisplay: false).externalDisplay == false)
    #expect(Request.none.externalDisplay == nil)
}

@Test func aSilenceOfMoreThanThirtySecondsCountsAsSleep() {
    #expect(Limits().sleepGap == 30)
}
