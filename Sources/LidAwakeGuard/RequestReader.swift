import Foundation
import LidAwakeCore

/// Reads the app's request file as untrusted input. Spec 4.4.
enum RequestReader {
    /// A modification time this far in the future is still accepted, to allow for clock rounding.
    static let futureSkew: TimeInterval = 2

    /// A request, and when its file was last written. `modified` is set
    /// whenever a regular file owned by the right user was found.
    struct Reading: Equatable {
        var request: Request
        var modified: Date?
    }

    static func read(path: String, ownerUID: uid_t, now: Date, timeout: TimeInterval) -> Request {
        readDetailed(path: path, ownerUID: ownerUID, now: now, timeout: timeout).request
    }

    static func readDetailed(path: String, ownerUID: uid_t, now: Date, timeout: TimeInterval) -> Reading {
        // O_NOFOLLOW refuses a symbolic link; O_NONBLOCK keeps a planted pipe from blocking the guard.
        let descriptor = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return Reading(request: .none, modified: nil) }
        defer { close(descriptor) }

        var info = stat()
        guard fstat(descriptor, &info) == 0,
              (info.st_mode & S_IFMT) == S_IFREG,
              info.st_uid == ownerUID else { return Reading(request: .none, modified: nil) }

        let modified = Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec)
                            + TimeInterval(info.st_mtimespec.tv_nsec) / 1_000_000_000)
        let age = now.timeIntervalSince(modified)
        // A time in the future would otherwise keep a dead app's request fresh for ever.
        guard age >= -futureSkew, age <= timeout else { return Reading(request: .none, modified: modified) }

        var buffer = [UInt8](repeating: 0, count: RequestLine.maxBytes + 1)
        let count = Darwin.read(descriptor, &buffer, buffer.count)
        guard count > 0, count <= RequestLine.maxBytes,
              let text = String(bytes: buffer[0..<count], encoding: .utf8) else { return Reading(request: .none, modified: modified) }
        return Reading(request: RequestLine.parse(text), modified: modified)
    }
}
