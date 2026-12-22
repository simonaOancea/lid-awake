import Foundation
import Testing
import LidAwakeCore
@testable import LidAwakeGuard

private let hold = Request.hold(count: 1, externalDisplay: false)

private func read(_ path: String, owner: uid_t = getuid(), now: Date = Date()) -> Request {
    RequestReader.read(path: path, ownerUID: owner, now: now, timeout: 30)
}

@Test func readsAFreshRequest() {
    let directory = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: directory) }
    write("v1 hold 1\n", to: directory + "/hold")
    #expect(read(directory + "/hold") == hold)
}

@Test func aMissingFileIsNoRequest() {
    let directory = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: directory) }
    #expect(read(directory + "/hold") == .none)
}

@Test func aRequestIsFreshForThirtySeconds() {
    let directory = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: directory) }
    let now = Date()
    write("v1 hold 1", to: directory + "/hold", modified: now.addingTimeInterval(-29))
    #expect(read(directory + "/hold", now: now) == hold)
    write("v1 hold 1", to: directory + "/hold", modified: now.addingTimeInterval(-31))
    #expect(read(directory + "/hold", now: now) == .none)
}

@Test func aModificationTimeInTheFutureIsRefused() {
    let directory = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: directory) }
    let now = Date()
    write("v1 hold 1", to: directory + "/hold", modified: now.addingTimeInterval(3600))
    #expect(read(directory + "/hold", now: now) == .none)
    write("v1 hold 1", to: directory + "/hold", modified: now.addingTimeInterval(1))
    #expect(read(directory + "/hold", now: now) == hold)
}

@Test func aFileOwnedBySomeoneElseIsRefused() {
    let directory = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: directory) }
    write("v1 hold 1", to: directory + "/hold")
    #expect(read(directory + "/hold", owner: getuid() + 1) == .none)
}

@Test func aSymbolicLinkIsRefused() throws {
    let directory = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: directory) }
    write("v1 hold 1", to: directory + "/real")
    try FileManager.default.createSymbolicLink(atPath: directory + "/hold", withDestinationPath: directory + "/real")
    #expect(read(directory + "/real") == hold)
    #expect(read(directory + "/hold") == .none)
}

@Test func aFolderInPlaceOfTheFileIsRefused() throws {
    let directory = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: directory) }
    try FileManager.default.createDirectory(atPath: directory + "/hold", withIntermediateDirectories: false)
    #expect(read(directory + "/hold") == .none)
}

@Test func aNamedPipeDoesNotBlockAndIsRefused() {
    let directory = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: directory) }
    #expect(mkfifo(directory + "/hold", 0o644) == 0)
    #expect(read(directory + "/hold") == .none)
}

@Test func oversizedEmptyAndUnreadableContentIsRefused() {
    let directory = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: directory) }
    write("v1 hold 1" + String(repeating: " ", count: 200), to: directory + "/hold")
    #expect(read(directory + "/hold") == .none)
    write("", to: directory + "/hold")
    #expect(read(directory + "/hold") == .none)
    FileManager.default.createFile(atPath: directory + "/hold", contents: Data([0xFF, 0xFE, 0xFD]))
    #expect(read(directory + "/hold") == .none)
    write("please stay awake", to: directory + "/hold")
    #expect(read(directory + "/hold") == .none)
}

@Test func reportsWhenTheRequestWasWritten() {
    let directory = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: directory) }
    let now = Date()
    write("v1 hold 1", to: directory + "/hold", modified: now.addingTimeInterval(-10))
    let reading = RequestReader.readDetailed(path: directory + "/hold", ownerUID: getuid(), now: now, timeout: 30)
    #expect(reading.request == hold)
    #expect(abs((reading.modified ?? .distantPast).timeIntervalSince(now.addingTimeInterval(-10))) < 1)
    let missing = RequestReader.readDetailed(path: directory + "/nothing", ownerUID: getuid(), now: now, timeout: 30)
    #expect(missing == RequestReader.Reading(request: .none, modified: nil))
}
