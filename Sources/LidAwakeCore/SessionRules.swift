import Foundation

/// One record from `~/.claude/sessions/<pid>.json`, reduced to what the rules need. Spec 4.3.
public struct SessionRecord: Equatable, Sendable {
    public var pid: Int32
    public var cwd: String
    /// When Claude Code says the session started.
    public var startedAt: Date?
    /// When the process started, as Claude Code read it from `ps`.
    public var processStartedAt: Date?
    /// Nil when the record has no `status` field (an older Claude Code).
    public var status: String?
    public var statusUpdatedAt: Date?

    public init(pid: Int32, cwd: String, startedAt: Date? = nil, processStartedAt: Date? = nil,
                status: String? = nil, statusUpdatedAt: Date? = nil) {
        self.pid = pid
        self.cwd = cwd
        self.startedAt = startedAt
        self.processStartedAt = processStartedAt
        self.status = status
        self.statusUpdatedAt = statusUpdatedAt
    }
}

/// One running process, as far as the rules care.
public struct ProcessEntry: Equatable, Sendable {
    public var pid: Int32
    public var parent: Int32
    public var name: String
    public var startedAt: Date

    public init(pid: Int32, parent: Int32, name: String, startedAt: Date) {
        self.pid = pid
        self.parent = parent
        self.name = name
        self.startedAt = startedAt
    }
}

public struct Session: Equatable, Sendable {
    public var pid: Int32
    /// The last part of the session's folder, e.g. `nothing-threw`.
    public var name: String

    public init(pid: Int32, name: String) {
        self.pid = pid
        self.name = name
    }
}

/// What the detector found on one scan.
public struct Sessions: Equatable, Sendable {
    public var working: [Session]
    public var waiting: [Session]
    /// Sessions that have said `busy` for a long time without a `caffeinate` child.
    public var disagreeing: [Session]

    public init(working: [Session] = [], waiting: [Session] = [], disagreeing: [Session] = []) {
        self.working = working
        self.waiting = waiting
        self.disagreeing = disagreeing
    }
}

/// Which Claude Code sessions are working and which are waiting. Spec 4.3.
///
/// The session records are Claude Code's own bookkeeping and can change in
/// any release, so everything that depends on their shape is in this file.
public enum SessionRules {
    /// A start time this far from the recorded one still counts as the same process.
    public static let startSkew: TimeInterval = 2
    /// `busy` for longer than this without a `caffeinate` child is worth a log line.
    public static let disagreementAfter: TimeInterval = 600
    /// No record is anywhere near this big. A larger file is not parsed.
    public static let maxRecordBytes = 65_536

    /// Nil when the data is not a session record.
    public static func parse(_ data: Data) -> SessionRecord? {
        guard data.count <= maxRecordBytes,
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let pid = object["pid"] as? Int, pid > 0, pid <= Int(Int32.max) else { return nil }
        func date(_ key: String) -> Date? {
            (object[key] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
        }
        return SessionRecord(pid: Int32(pid),
                             cwd: object["cwd"] as? String ?? "",
                             startedAt: date("startedAt"),
                             processStartedAt: (object["procStart"] as? String).flatMap(parseProcessStart),
                             status: object["status"] as? String,
                             statusUpdatedAt: date("statusUpdatedAt"))
    }

    /// Claude Code records the start as `ps -o lstart=` prints it in the C
    /// locale and UTC: `Wed Dec 23 06:37:07 2026`, with a padded day number.
    static func parseProcessStart(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "EEE MMM d HH:mm:ss yyyy"
        return formatter.date(from: text.split(separator: " ").joined(separator: " "))
    }

    public static func evaluate(records: [SessionRecord], processes: [ProcessEntry], now: Date) -> Sessions {
        var byPid: [Int32: ProcessEntry] = [:]
        var caffeinated = Set<Int32>()
        for process in processes {
            byPid[process.pid] = process
            if process.name == "caffeinate" { caffeinated.insert(process.parent) }
        }

        var result = Sessions()
        for record in records.sorted(by: { $0.pid < $1.pid }) {
            guard let process = byPid[record.pid], isSameProcess(record, process) else { continue }
            let session = Session(pid: record.pid, name: name(of: record.cwd))
            switch record.status {
            case "busy"?:
                result.working.append(session)
                if !caffeinated.contains(record.pid), let since = record.statusUpdatedAt,
                   now.timeIntervalSince(since) > disagreementAfter {
                    result.disagreeing.append(session)
                }
            case "waiting"?:
                result.waiting.append(session)
            case nil:
                // An older Claude Code writes no status. It keeps a `caffeinate` child while it works.
                if caffeinated.contains(record.pid) { result.working.append(session) }
            default:
                // `idle`, and any value this build does not know, is not working.
                break
            }
        }
        return result
    }

    /// A process id is reused after its owner exits, so a live process with
    /// the record's number is only the session if it started when the record says.
    static func isSameProcess(_ record: SessionRecord, _ process: ProcessEntry) -> Bool {
        if let recorded = record.processStartedAt {
            return abs(process.startedAt.timeIntervalSince(recorded)) <= startSkew
        }
        // Without a readable process start: a process that took over the number
        // of a dead session can only have started after that session did.
        if let started = record.startedAt {
            return process.startedAt <= started.addingTimeInterval(startSkew)
        }
        return false
    }

    static func name(of cwd: String) -> String {
        let last = cwd.split(separator: "/").last.map(String.init) ?? ""
        return last.isEmpty || last == "?" ? "a session" : String(last.prefix(40))
    }
}
