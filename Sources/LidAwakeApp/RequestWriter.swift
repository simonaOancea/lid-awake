import Foundation
import LidAwakeCore

/// Writes the request the guard reads. Spec 4.4.
///
/// The guard may read at any moment, so the line goes into a second file in
/// the same folder, which is then renamed over the request. A reader sees the
/// old line or the new one, never half of one.
struct RequestWriter {
    struct WriteError: Error, CustomStringConvertible {
        let description: String
    }

    let path: String

    func write(_ request: Request) throws {
        guard let line = RequestLine.format(request) else { return }
        let temporary = path + ".new"
        let descriptor = open(temporary, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC, 0o644)
        guard descriptor >= 0 else {
            throw WriteError(description: "cannot create \(temporary): \(String(cString: strerror(errno)))")
        }
        let bytes = Array((line + "\n").utf8)
        let written = Darwin.write(descriptor, bytes, bytes.count)
        let problem = errno
        close(descriptor)
        guard written == bytes.count else {
            unlink(temporary)
            throw WriteError(description: "cannot write \(temporary): \(String(cString: strerror(problem)))")
        }
        guard rename(temporary, path) == 0 else {
            let problem = errno
            unlink(temporary)
            throw WriteError(description: "cannot replace \(path): \(String(cString: strerror(problem)))")
        }
    }
}
