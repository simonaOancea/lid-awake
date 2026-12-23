import Foundation
import Testing
@testable import LidAwakeCore

private let now = Date(timeIntervalSince1970: 1_798_010_000)
/// 2026-12-23 06:37:07 UTC, the start time in the sample record below.
private let started = Date(timeIntervalSince1970: 1_798_007_827)

/// A record as Claude Code 2.1 writes it, copied from the target Mac.
private let sample = """
{"pid":56737,"sessionId":"ba18e96d","cwd":"/Users/someone/Projects/nothing-threw","startedAt":1798007830002,\
"procStart":"Wed Dec 23 06:37:07 2026","version":"2.1.322","kind":"interactive","entrypoint":"cli",\
"status":"busy","updatedAt":1798007833311,"statusUpdatedAt":1798007833311}
"""

private func record(_ pid: Int32 = 100, status: String? = "busy", cwd: String = "/work/shop",
                    statusUpdatedAt: Date? = nil) -> SessionRecord {
    SessionRecord(pid: pid, cwd: cwd, startedAt: started.addingTimeInterval(3), processStartedAt: started,
                  status: status, statusUpdatedAt: statusUpdatedAt)
}

private func process(_ pid: Int32 = 100, parent: Int32 = 1, name: String = "claude",
                     startedAt: Date = started) -> ProcessEntry {
    ProcessEntry(pid: pid, parent: parent, name: name, startedAt: startedAt)
}

// MARK: Reading a record

@Test func aRealRecordIsRead() {
    let parsed = SessionRules.parse(Data(sample.utf8))
    #expect(parsed?.pid == 56737)
    #expect(parsed?.cwd == "/Users/someone/Projects/nothing-threw")
    #expect(parsed?.status == "busy")
    #expect(parsed?.processStartedAt == started)
    #expect(parsed?.startedAt == Date(timeIntervalSince1970: 1_798_007_830.002))
    #expect(parsed?.statusUpdatedAt == Date(timeIntervalSince1970: 1_798_007_833.311))
}

@Test func aRecordWithoutAStatusIsReadWithNoStatus() {
    let parsed = SessionRules.parse(Data(#"{"pid":7,"cwd":"/a","startedAt":1798007830002}"#.utf8))
    #expect(parsed?.pid == 7)
    #expect(parsed?.status == nil)
    #expect(parsed?.processStartedAt == nil)
}

@Test func aSingleDigitDayIsReadThroughItsPadding() {
    // `ps` pads the day number with a second space.
    #expect(SessionRules.parseProcessStart("Thu Dec  3 06:37:07 2026") == Date(timeIntervalSince1970: 1_796_279_827))
}

@Test(arguments: ["", "not json", "[1,2]", #"{"cwd":"/a"}"#, #"{"pid":"12"}"#, #"{"pid":0}"#, #"{"pid":-4}"#,
                  #"{"pid":12,"cwd":"/a""#])
func whatIsNotARecordIsRefused(text: String) {
    #expect(SessionRules.parse(Data(text.utf8)) == nil)
}

@Test func anOversizedFileIsNotParsed() {
    let padding = String(repeating: " ", count: SessionRules.maxRecordBytes)
    #expect(SessionRules.parse(Data((#"{"pid":7}"# + padding).utf8)) == nil)
}

// MARK: Working and waiting

@Test func aBusySessionWithALiveProcessIsWorking() {
    let found = SessionRules.evaluate(records: [record()], processes: [process()], now: now)
    #expect(found.working == [Session(pid: 100, name: "shop")])
    #expect(found.waiting.isEmpty)
}

@Test func aWaitingSessionIsWaitingAndNotWorking() {
    let found = SessionRules.evaluate(records: [record(status: "waiting")], processes: [process()], now: now)
    #expect(found.working.isEmpty)
    #expect(found.waiting == [Session(pid: 100, name: "shop")])
}

@Test(arguments: ["idle", "BUSY", "thinking", ""])
func idleAndUnknownStatusesAreNotWorking(status: String) {
    let found = SessionRules.evaluate(records: [record(status: status)], processes: [process()], now: now)
    #expect(found == Sessions())
}

@Test func aSessionWhoseProcessIsGoneIsIgnored() {
    let found = SessionRules.evaluate(records: [record()], processes: [process(200)], now: now)
    #expect(found == Sessions())
}

@Test func aProcessThatReusedTheNumberIsNotTheSession() {
    let later = process(startedAt: started.addingTimeInterval(3600))
    #expect(SessionRules.evaluate(records: [record()], processes: [later], now: now) == Sessions())
}

@Test func aStartTimeOffByOneSecondIsTheSameProcess() {
    let rounded = process(startedAt: started.addingTimeInterval(0.9))
    #expect(SessionRules.evaluate(records: [record()], processes: [rounded], now: now).working.count == 1)
}

@Test func withoutAReadableProcessStartTheSessionStartDecides() {
    var unreadable = record()
    unreadable.processStartedAt = nil
    // Started before the session did: the same process.
    #expect(SessionRules.evaluate(records: [unreadable], processes: [process()], now: now).working.count == 1)
    // Started after the session did: a different process that took the number.
    let later = process(startedAt: started.addingTimeInterval(60))
    #expect(SessionRules.evaluate(records: [unreadable], processes: [later], now: now) == Sessions())
    // Nothing to compare against: ignored.
    unreadable.startedAt = nil
    #expect(SessionRules.evaluate(records: [unreadable], processes: [process()], now: now) == Sessions())
}

@Test func anOlderRecordWithoutStatusWorksWhileItHasACaffeinateChild() {
    let old = record(status: nil)
    let caffeinate = process(300, parent: 100, name: "caffeinate")
    #expect(SessionRules.evaluate(records: [old], processes: [process(), caffeinate], now: now).working.count == 1)
    #expect(SessionRules.evaluate(records: [old], processes: [process()], now: now) == Sessions())
    // Somebody else's caffeinate does not count.
    let other = process(300, parent: 999, name: "caffeinate")
    #expect(SessionRules.evaluate(records: [old], processes: [process(), other], now: now) == Sessions())
}

@Test func severalSessionsAreCountedInAStableOrder() {
    let records = [record(300, cwd: "/c"), record(100, cwd: "/a"), record(200, status: "waiting", cwd: "/b")]
    let processes = [process(100), process(200), process(300)]
    let found = SessionRules.evaluate(records: records, processes: processes, now: now)
    #expect(found.working == [Session(pid: 100, name: "a"), Session(pid: 300, name: "c")])
    #expect(found.waiting == [Session(pid: 200, name: "b")])
}

// MARK: The disagreement log

@Test func busyForTenMinutesWithoutCaffeinateIsADisagreementButStillWorking() {
    let long = record(statusUpdatedAt: now.addingTimeInterval(-601))
    let found = SessionRules.evaluate(records: [long], processes: [process()], now: now)
    #expect(found.working.count == 1)
    #expect(found.disagreeing == [Session(pid: 100, name: "shop")])
}

@Test func busyForTenMinutesWithCaffeinateIsNoDisagreement() {
    let long = record(statusUpdatedAt: now.addingTimeInterval(-601))
    let caffeinate = process(300, parent: 100, name: "caffeinate")
    let found = SessionRules.evaluate(records: [long], processes: [process(), caffeinate], now: now)
    #expect(found.disagreeing.isEmpty)
}

@Test func busyForAShortTimeIsNoDisagreement() {
    let short = record(statusUpdatedAt: now.addingTimeInterval(-599))
    #expect(SessionRules.evaluate(records: [short], processes: [process()], now: now).disagreeing.isEmpty)
}

// MARK: Names

@Test(arguments: [("/Users/someone/Projects/nothing-threw", "nothing-threw"), ("/Users/someone/", "someone"),
                  ("/", "a session"), ("", "a session"), ("?", "a session")])
func theNameIsTheLastPartOfTheFolder(cwd: String, expected: String) {
    #expect(SessionRules.name(of: cwd) == expected)
}

@Test func aVeryLongFolderNameIsCut() {
    #expect(SessionRules.name(of: "/x/" + String(repeating: "n", count: 90)).count == 40)
}
