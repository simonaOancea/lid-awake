import Foundation

/// The app's own log, one line per thing worth knowing later. With no path it
/// prints, which is what a dry run uses. It is the guard's log in miniature;
/// the two are separate because the guard must not depend on app code.
final class AppLog {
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
        let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
        if size >= maxBytes {
            try? FileManager.default.removeItem(atPath: path + ".1")
            try? FileManager.default.moveItem(atPath: path, toPath: path + ".1")
        }
        if let handle = FileHandle(forWritingAtPath: path) {
            // A log that cannot be written must never stop the app.
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
            try? handle.close()
        } else {
            FileManager.default.createFile(atPath: path, contents: Data(line.utf8),
                                           attributes: [.posixPermissions: 0o644])
        }
    }
}
