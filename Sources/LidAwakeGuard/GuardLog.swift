import Foundation

/// A small append-only log. With no path it prints, which is what dry-run uses.
final class GuardLog {
    private let path: String?
    private let maxBytes: Int
    private let formatter = ISO8601DateFormatter()

    init(path: String?, maxBytes: Int = 1_000_000) {
        self.path = path
        self.maxBytes = maxBytes
    }

    func write(_ message: String, now: Date = Date()) {
        let line = "\(formatter.string(from: now)) \(message)\n"
        guard let path else {
            print(line, terminator: "")
            fflush(stdout)
            return
        }
        rotateIfNeeded(path)
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            FileManager.default.createFile(atPath: path, contents: Data(line.utf8),
                                           attributes: [.posixPermissions: 0o644])
        }
    }

    /// Keeps one previous file, so the log never uses more than twice `maxBytes`.
    private func rotateIfNeeded(_ path: String) {
        let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
        guard size >= maxBytes else { return }
        let previous = path + ".1"
        try? FileManager.default.removeItem(atPath: previous)
        try? FileManager.default.moveItem(atPath: path, toPath: previous)
    }
}
