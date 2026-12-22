import Foundation

/// The one-line request format. Spec 4.4.
///
///     v1 hold <count> [ext]
///     v1 release <finished|waiting|off> [ext]
///
/// `ext` means an external display is in use. Anything else parses as `.none`.
public enum RequestLine {
    /// The guard never reads more than this many bytes of a request.
    public static let maxBytes = 128

    public static func parse(_ text: String) -> Request {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: " ", omittingEmptySubsequences: false)
            .map(String.init)
        guard parts.count == 3 || parts.count == 4, parts[0] == "v1" else { return .none }
        let externalDisplay = parts.count == 4
        if externalDisplay && parts[3] != "ext" { return .none }
        switch parts[1] {
        case "hold":
            guard let count = Int(parts[2]), (1...999).contains(count), String(count) == parts[2] else { return .none }
            return .hold(count: count, externalDisplay: externalDisplay)
        case "release":
            guard let reason = ReleaseReason(rawValue: parts[2]) else { return .none }
            return .release(reason: reason, externalDisplay: externalDisplay)
        default:
            return .none
        }
    }

    /// The line for a request, without a newline. Nil for `.none`, which has no line.
    public static func format(_ request: Request) -> String? {
        switch request {
        case .hold(let count, let externalDisplay):
            return "v1 hold \(count)" + (externalDisplay ? " ext" : "")
        case .release(let reason, let externalDisplay):
            return "v1 release \(reason.rawValue)" + (externalDisplay ? " ext" : "")
        case .none:
            return nil
        }
    }
}
