import Foundation
import Testing
@testable import LidAwakeGuard

private func mode(_ path: String) -> Int {
    ((try? FileManager.default.attributesOfItem(atPath: path)[.posixPermissions]) as? Int) ?? -1
}

@Test func preparesBothFoldersAndNamesTheFiles() throws {
    let base = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: base) }
    let directory = base + "/run"
    let paths = try RunDirectory.prepare(directory, ownerUID: getuid(), changeOwner: false)
    #expect(paths == RunDirectory.Paths(request: directory + "/request/hold", status: directory + "/status.json"))
    #expect(mode(directory) == 0o755)
    #expect(mode(directory + "/request") == 0o755)
}

@Test func preparingTwiceIsFineAndRepairsPermissions() throws {
    let base = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: base) }
    let directory = base + "/run"
    _ = try RunDirectory.prepare(directory, ownerUID: getuid(), changeOwner: false)
    try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: directory + "/request")
    _ = try RunDirectory.prepare(directory, ownerUID: getuid(), changeOwner: false)
    #expect(mode(directory + "/request") == 0o755)
}

@Test func refusesAFileOrALinkWhereAFolderBelongs() throws {
    let base = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: base) }
    let directory = base + "/run"
    try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: false)
    FileManager.default.createFile(atPath: directory + "/request", contents: nil)
    #expect(throws: RunDirectory.SetupError.self) {
        try RunDirectory.prepare(directory, ownerUID: getuid(), changeOwner: false)
    }
    try FileManager.default.removeItem(atPath: directory + "/request")
    try FileManager.default.createSymbolicLink(atPath: directory + "/request", withDestinationPath: base)
    #expect(throws: RunDirectory.SetupError.self) {
        try RunDirectory.prepare(directory, ownerUID: getuid(), changeOwner: false)
    }
}

@Test func failsWhenTheParentDoesNotExist() {
    #expect(throws: RunDirectory.SetupError.self) {
        try RunDirectory.prepare("/nonexistent-\(UUID().uuidString)/run", ownerUID: getuid(), changeOwner: false)
    }
}
