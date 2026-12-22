import Foundation
import Testing
@testable import LidAwakeCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func sampleStatus() -> Status {
    var state = GuardState()
    state.phase = .notice
    state.reason = .tooWarm
    state.lidShutSince = now.addingTimeInterval(-600)
    state.noticeEndsAt = now.addingTimeInterval(15)
    state.lastRun = RunRecord(lidShutAt: now.addingTimeInterval(-9000), endedAt: now.addingTimeInterval(-8000),
                              reason: .finished, batteryAtShut: 90, batteryAtEnd: 84)
    let readings = Readings(request: .hold(count: 2, externalDisplay: false), lidClosed: true, externalDisplay: false,
                            onCharger: false, batteryPercent: 71, heatLevel: 1)
    return Status(state: state, readings: readings, now: now)
}

@Test func statusIsBuiltFromStateAndReadings() {
    let status = sampleStatus()
    #expect(status.v == 1)
    #expect(status.phase == .notice)
    #expect(status.switchOn)
    #expect(status.reason == .tooWarm)
    #expect(status.lidClosed)
    #expect(status.batteryPercent == 71)
    #expect(status.heatLevel == 1)
    #expect(status.updatedAt == now)
}

@Test func statusSurvivesARoundTrip() {
    let status = sampleStatus()
    #expect(StatusFile.decode(StatusFile.encode(status)) == status)
}

@Test func anIdleStatusWithNothingOptionalRoundTrips() {
    let readings = Readings(request: .none, lidClosed: false, externalDisplay: false,
                            onCharger: true, batteryPercent: 100, heatLevel: 0)
    let status = Status(state: GuardState(), readings: readings, now: now)
    #expect(!status.switchOn)
    #expect(StatusFile.decode(StatusFile.encode(status)) == status)
}

@Test func datesAreWrittenAsSecondsSince1970() throws {
    let object = try JSONSerialization.jsonObject(with: StatusFile.encode(sampleStatus())) as? [String: Any]
    #expect(object?["updatedAt"] as? Double == 1_800_000_000)
    #expect(object?["phase"] as? String == "notice")
    #expect(object?["reason"] as? String == "tooWarm")
}

@Test func rejectsOtherVersionsAndGarbage() {
    #expect(StatusFile.decode(Data("not json".utf8)) == nil)
    #expect(StatusFile.decode(Data("{}".utf8)) == nil)
    var object = (try? JSONSerialization.jsonObject(with: StatusFile.encode(sampleStatus())) as? [String: Any]) ?? [:]
    object["v"] = 2
    let other = (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    #expect(StatusFile.decode(other) == nil)
}
