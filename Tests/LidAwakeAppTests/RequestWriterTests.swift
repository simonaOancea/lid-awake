import Foundation
import Testing
import LidAwakeCore
@testable import LidAwakeApp
@testable import LidAwakeGuard

@Test func theRequestIsOneLine() throws {
    let directory = makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(atPath: directory) }
    let writer = RequestWriter(path: directory + "/hold")
    try writer.write(.hold(count: 2, externalDisplay: true))
    #expect(contents(of: directory + "/hold") == "v1 hold 2 ext\n")
    try writer.write(.release(reason: .finished, externalDisplay: false))
    #expect(contents(of: directory + "/hold") == "v1 release finished\n")
}

@Test func nothingButTheRequestIsLeftInTheFolder() throws {
    let directory = makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(atPath: directory) }
    let writer = RequestWriter(path: directory + "/hold")
    try writer.write(.hold(count: 1, externalDisplay: false))
    try writer.write(.hold(count: 1, externalDisplay: false))
    #expect(try FileManager.default.contentsOfDirectory(atPath: directory) == ["hold"])
}

@Test func theGuardReadsWhatTheAppWrites() throws {
    let directory = makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(atPath: directory) }
    try RequestWriter(path: directory + "/hold").write(.hold(count: 3, externalDisplay: true))
    let read = RequestReader.read(path: directory + "/hold", ownerUID: getuid(), now: Date(), timeout: 30)
    #expect(read == .hold(count: 3, externalDisplay: true))
}

@Test func aRewriteMakesTheRequestFreshAgain() throws {
    let directory = makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(atPath: directory) }
    let path = directory + "/hold"
    let writer = RequestWriter(path: path)
    try writer.write(.hold(count: 1, externalDisplay: false))
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -120)], ofItemAtPath: path)
    #expect(RequestReader.read(path: path, ownerUID: getuid(), now: Date(), timeout: 30) == .none)
    try writer.write(.hold(count: 1, externalDisplay: false))
    #expect(RequestReader.read(path: path, ownerUID: getuid(), now: Date(), timeout: 30)
            == .hold(count: 1, externalDisplay: false))
}

@Test func aMissingFolderIsAnErrorThatSaysWhere() {
    let writer = RequestWriter(path: "/nonexistent-lid-awake/request/hold")
    #expect(throws: RequestWriter.WriteError.self) { try writer.write(.hold(count: 1, externalDisplay: false)) }
    do {
        try writer.write(.hold(count: 1, externalDisplay: false))
    } catch {
        #expect("\(error)".contains("/nonexistent-lid-awake/request/hold.new"))
    }
}

@Test func noRequestMeansNothingIsWritten() throws {
    let directory = makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(atPath: directory) }
    try RequestWriter(path: directory + "/hold").write(.none)
    #expect(try FileManager.default.contentsOfDirectory(atPath: directory).isEmpty)
}
