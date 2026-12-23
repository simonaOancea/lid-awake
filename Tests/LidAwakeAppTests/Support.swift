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

/// A preference store that lives in memory, so that running the tests leaves
/// nothing in the owner's preferences folder.
final class MemoryStore: PreferenceStore {
    private var values: [String: Any] = [:]

    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}

final class TemporaryPreferences {
    let store = MemoryStore()
    private(set) lazy var preferences = Preferences(store: store)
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
