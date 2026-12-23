import Foundation
import Testing
@testable import LidAwakeCore

private let utc = TimeZone(identifier: "UTC")!

/// A time of day on 2026-12-23, UTC.
private func at(_ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
    Date(timeIntervalSince1970: 1_797_984_000 + TimeInterval(hour * 3600 + minute * 60 + second))
}

private func run(_ reason: StopReason, from: Date = at(13, 28), to: Date = at(14, 11),
                 battery: (Int, Int) = (78, 71)) -> RunRecord {
    RunRecord(lidShutAt: from, endedAt: to, reason: reason, batteryAtShut: battery.0, batteryAtEnd: battery.1)
}

// MARK: The summary. Spec 5.2.

@Test func theFinishedSummaryMatchesTheSpec() {
    let summary = Wording.summary(run(.finished), notes: RunNotes(finishedAt: at(14, 10)), timeZone: utc)
    #expect(summary.lines == ["Lid shut 13:28 – 14:11. Awake 43 min.",
                              "Claude finished at 14:10. Battery 78% → 71%."])
    #expect(summary.menuLine == "43 min, Claude finished 14:10")
    #expect(summary.isSafetyStop == false)
    #expect(summary.endedAt == at(14, 11))
}

@Test func theTooWarmSummaryMatchesTheSpec() {
    let summary = Wording.summary(run(.tooWarm, to: at(14, 2)), notes: RunNotes(stillWorking: 1), timeZone: utc)
    #expect(summary.lines == ["Lid shut 13:28 – 14:02. Awake 34 min.",
                              "Stopped: too warm. 1 session was still working."])
    #expect(summary.menuLine == "34 min, stopped: too warm")
    #expect(summary.isSafetyStop)
}

@Test func aFinishedSummaryWithoutNotesStillReads() {
    // The app was restarted during the run and lost its notes.
    let summary = Wording.summary(run(.finished), notes: RunNotes(), timeZone: utc)
    #expect(summary.lines[1] == "Claude finished. Battery 78% → 71%.")
    #expect(summary.menuLine == "43 min, Claude finished")
}

@Test func theWaitingSummaryNamesTheSession() {
    let summary = Wording.summary(run(.waiting), notes: RunNotes(waitingIn: "nothing-threw"), timeZone: utc)
    #expect(summary.lines[1] == "Claude is waiting for your answer in nothing-threw. Battery 78% → 71%.")
    #expect(summary.menuLine == "43 min, waiting for your answer")
}

@Test(arguments: [(StopReason.batteryLow, "Stopped: battery low. 2 sessions were still working."),
                  (.timeLimit, "Stopped: time limit. 2 sessions were still working."),
                  (.toolProblem, "Stopped: tool problem. The app stopped answering the guard.")])
func everySafetyStopSaysWhy(reason: StopReason, expected: String) {
    let summary = Wording.summary(run(reason), notes: RunNotes(stillWorking: 2), timeZone: utc)
    #expect(summary.lines[1] == expected)
    #expect(summary.isSafetyStop)
}

@Test func aSafetyStopWithNothingWorkingSaysOnlyWhy() {
    #expect(Wording.summary(run(.timeLimit), notes: RunNotes(stillWorking: 0), timeZone: utc).lines[1]
            == "Stopped: time limit.")
    #expect(Wording.summary(run(.timeLimit), notes: RunNotes(), timeZone: utc).lines[1] == "Stopped: time limit.")
}

@Test func openingTheLidEarlySaysWhatWasStillWorking() {
    let busy = Wording.summary(run(.lidOpened), notes: RunNotes(stillWorking: 2), timeZone: utc)
    #expect(busy.lines[1] == "You opened the lid. 2 sessions were still working. Battery 78% → 71%.")
    #expect(busy.menuLine == "43 min, lid opened")
    #expect(busy.isSafetyStop == false)
    let quiet = Wording.summary(run(.lidOpened), notes: RunNotes(stillWorking: 0), timeZone: utc)
    #expect(quiet.lines[1] == "You opened the lid before the Mac slept. Battery 78% → 71%.")
}

@Test func switchingOffIsSaidPlainly() {
    #expect(Wording.summary(run(.off), notes: RunNotes(), timeZone: utc).lines[1]
            == "lid-awake was switched off. Battery 78% → 71%.")
}

@Test func timesAreShownInTheGivenTimeZone() {
    let bucharest = TimeZone(identifier: "Europe/Bucharest")!
    #expect(Wording.clock(at(13, 28), timeZone: bucharest) == "15:28")
    #expect(Wording.clock(at(23, 59, 59), timeZone: utc) == "23:59")
}

@Test(arguments: [(0.0, "0 s"), (20.4, "20 s"), (59.4, "59 s"), (60.0, "1 min"), (2_580.0, "43 min"),
                  (3_600.0, "1 h"), (4_320.0, "1 h 12 min"), (7_200.0, "2 h"), (-5.0, "0 s")])
func durationsAreShort(seconds: Double, expected: String) {
    #expect(Wording.duration(seconds) == expected)
}

// MARK: The messages. Spec 5.4.

@Test func theFinishedMessageMatchesTheSpec() {
    #expect(Wording.finishedMessage(at: at(14, 10), lidShutSince: at(13, 27), battery: 71, timeZone: utc)
            == "lid-awake: Claude finished at 14:10 after 43 min. Mac is going to sleep. Battery 71%.")
}

@Test func theFinishedMessageWithoutALidTimeLeavesTheDurationOut() {
    #expect(Wording.finishedMessage(at: at(14, 10), lidShutSince: nil, battery: 71, timeZone: utc)
            == "lid-awake: Claude finished at 14:10. Mac is going to sleep. Battery 71%.")
}

@Test func theWaitingMessageMatchesTheSpec() {
    #expect(Wording.waitingMessage(in: "nothing-threw")
            == "lid-awake: Claude is waiting for your answer in nothing-threw. Mac sleeps in 1 min.")
    #expect(Wording.waitingMessage(in: nil) == "lid-awake: Claude is waiting for your answer. Mac sleeps in 1 min.")
}

@Test func theStopMessageMatchesTheSpec() {
    #expect(Wording.stopMessage(reason: .tooWarm, at: at(14, 2), stillWorking: 1, timeZone: utc)
            == "lid-awake: stopped at 14:02, too warm. 1 session was still working.")
    #expect(Wording.stopMessage(reason: .batteryLow, at: at(14, 2), stillWorking: 0, timeZone: utc)
            == "lid-awake: stopped at 14:02, battery low.")
}

@Test func countsReadNaturally() {
    #expect(Wording.working(1) == "1 session working")
    #expect(Wording.working(3) == "3 sessions working")
}
