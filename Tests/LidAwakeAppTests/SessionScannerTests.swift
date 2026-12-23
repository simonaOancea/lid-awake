import Foundation
import Testing
import LidAwakeCore
@testable import LidAwakeApp

private final class Folder {
    let path = makeTemporaryDirectory()
    private(set) lazy var scanner = SessionScanner(directory: path, processes: {
        [sessionProcess(pid: 100), sessionProcess(pid: 200)]
    })

    deinit { try? FileManager.default.removeItem(atPath: path) }

    func put(_ name: String, _ text: String) { write(text, to: path + "/" + name) }
}

@Test func recordsInTheFolderAreRead() {
    let folder = Folder()
    folder.put("100.json", sessionRecord(pid: 100, status: "busy"))
    folder.put("200.json", sessionRecord(pid: 200, status: "waiting", cwd: "/work/nothing-threw"))
    let found = folder.scanner.scan(now: testStart)
    #expect(found.working == [Session(pid: 100, name: "shop")])
    #expect(found.waiting == [Session(pid: 200, name: "nothing-threw")])
}

@Test func onlyRecordFilesAreOpened() {
    let folder = Folder()
    // Claude Code keeps a key file next to each record. It must never be read as one.
    folder.put("100.abcdef.key", sessionRecord(pid: 100, status: "busy"))
    folder.put("notes.txt", sessionRecord(pid: 200, status: "busy"))
    #expect(folder.scanner.scan(now: testStart) == Sessions())
}

@Test func aMissingFolderMeansNoSessions() {
    let scanner = SessionScanner(directory: "/nonexistent-lid-awake/sessions", processes: { [] })
    #expect(scanner.scan(now: testStart) == Sessions())
}

@Test func aRecordCaughtHalfWrittenKeepsItsLastValue() {
    let folder = Folder()
    folder.put("100.json", sessionRecord(pid: 100, status: "busy"))
    #expect(folder.scanner.scan(now: testStart).working.count == 1)

    folder.put("100.json", #"{"pid":100,"cwd":"/work/sh"#)
    #expect(folder.scanner.scan(now: testStart.addingTimeInterval(5)).working.count == 1)
    #expect(folder.scanner.scan(now: testStart.addingTimeInterval(15)).working.count == 1)
    // It is not kept for ever: a record that stays unreadable is dropped.
    #expect(folder.scanner.scan(now: testStart.addingTimeInterval(20)) == Sessions())
}

@Test func aRecordThatWasNeverReadableIsSkippedAndTheOthersCount() {
    let folder = Folder()
    folder.put("100.json", "not json at all")
    folder.put("200.json", sessionRecord(pid: 200, status: "busy"))
    #expect(folder.scanner.scan(now: testStart).working == [Session(pid: 200, name: "shop")])
}

@Test func aRemovedRecordIsGoneAtOnce() {
    let folder = Folder()
    folder.put("100.json", sessionRecord(pid: 100, status: "busy"))
    #expect(folder.scanner.scan(now: testStart).working.count == 1)
    try? FileManager.default.removeItem(atPath: folder.path + "/100.json")
    #expect(folder.scanner.scan(now: testStart.addingTimeInterval(5)) == Sessions())
}

@Test func whatIsNotAPlainSmallFileIsSkipped() throws {
    let folder = Folder()
    try FileManager.default.createDirectory(atPath: folder.path + "/100.json", withIntermediateDirectories: false)
    folder.put("200.json", sessionRecord(pid: 200, status: "busy")
               + String(repeating: " ", count: SessionRules.maxRecordBytes))
    #expect(folder.scanner.scan(now: testStart) == Sessions())
}

@Test func theRealProcessListContainsThisProcess() {
    let me = ProcessList.current().first { $0.pid == getpid() }
    #expect(me != nil)
    #expect(me?.parent == getppid())
    #expect(me.map { abs($0.startedAt.timeIntervalSinceNow) < 3_600 } == true)
    #expect(me?.name.isEmpty == false)
}
