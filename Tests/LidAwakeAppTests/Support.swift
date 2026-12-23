import Foundation
import LidAwakeCore
@testable import LidAwakeApp

/// A fresh folder under the system temporary directory. The caller removes it.
func makeTemporaryDirectory() -> String {
    let path = NSTemporaryDirectory() + "lid-awake-app-tests-" + UUID().uuidString
    try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    return path
}

func write(_ text: String, to path: String) {
    FileManager.default.createFile(atPath: path, contents: Data(text.utf8))
}

func contents(of path: String) -> String? {
    FileManager.default.contents(atPath: path).map { String(decoding: $0, as: UTF8.self) }
}

/// Preferences in a domain of their own, removed again when the test ends.
final class TemporaryPreferences {
    let suite = "lid-awake-tests-" + UUID().uuidString
    private(set) lazy var preferences = Preferences(suite: suite)

    deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }
}

/// 2026-12-23 14:00:00 UTC.
let testStart = Date(timeIntervalSince1970: 1_798_034_400)

/// A session record as Claude Code writes it, for a process that started one minute before `testStart`.
func sessionRecord(pid: Int32, status: String?, cwd: String = "/work/shop") -> String {
    let started = Int((testStart.timeIntervalSince1970 - 57) * 1000)
    let statusPart = status.map { #","status":"\#($0)""# } ?? ""
    return #"{"pid":\#(pid),"cwd":"\#(cwd)","startedAt":\#(started)\#(statusPart)}"#
}

func sessionProcess(pid: Int32) -> ProcessEntry {
    ProcessEntry(pid: pid, parent: 1, name: "claude", startedAt: testStart.addingTimeInterval(-60))
}
