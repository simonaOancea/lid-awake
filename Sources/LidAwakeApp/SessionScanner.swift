import Foundation
import LidAwakeCore

/// Reads Claude Code's session records and the process list, and applies the
/// session rules. Spec 4.3.
final class SessionScanner {
    /// A record that cannot be read for a moment keeps its last value this long.
    static let keepFor: TimeInterval = 15

    private let directory: String
    private let processes: () -> [ProcessEntry]
    private var lastGood: [String: (record: SessionRecord, at: Date)] = [:]

    init(directory: String, processes: @escaping () -> [ProcessEntry] = ProcessList.current) {
        self.directory = directory
        self.processes = processes
    }

    func scan(now: Date = Date()) -> Sessions {
        // The folder also holds each session's key file. Only the records are opened.
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? [])
            .filter { $0.hasSuffix(".json") }
        var records: [SessionRecord] = []
        var kept: [String: (record: SessionRecord, at: Date)] = [:]
        for name in names {
            if let record = read(directory + "/" + name) {
                records.append(record)
                kept[name] = (record, now)
            } else if let last = lastGood[name], (0...Self.keepFor).contains(now.timeIntervalSince(last.at)) {
                // Caught half-written. One unreadable moment must not look like
                // the end of the work, or the finished sound and message go out early.
                records.append(last.record)
                kept[name] = last
            }
        }
        lastGood = kept
        return SessionRules.evaluate(records: records, processes: processes(), now: now)
    }

    private func read(_ path: String) -> SessionRecord? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? Int, size <= SessionRules.maxRecordBytes,
              let data = FileManager.default.contents(atPath: path) else { return nil }
        return SessionRules.parse(data)
    }
}
