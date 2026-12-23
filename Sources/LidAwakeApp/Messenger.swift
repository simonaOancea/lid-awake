import Foundation

enum MessageOutcome: Equatable {
    /// Messages accepted the text. Delivery cannot be confirmed from here.
    case handedOver
    case failed(String)
    case timedOut
}

extension MessageOutcome {
    /// Why a message was not sent, in a form that is safe to log. What
    /// AppleScript says about a failure quotes the recipient, so only its
    /// error number, the figure in brackets at the end, is kept.
    var logReason: String? {
        switch self {
        case .handedOver:
            return nil
        case .timedOut:
            return "Messages did not answer in time"
        case .failed(let said):
            let trimmed = said.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasSuffix(")"), let open = trimmed.lastIndex(of: "("),
                  let number = Int(trimmed[trimmed.index(after: open)...].dropLast()) else { return "no error number" }
            return "error \(number)"
        }
    }
}

protocol MessageSending: AnyObject {
    func send(_ text: String, to recipient: String, completion: @escaping (MessageOutcome) -> Void)
}

/// Hands a text to the Messages app with AppleScript. Spec 5.4.
///
/// The text and the recipient travel as arguments of the script, never as
/// part of its source, so nothing in a folder name can change what it does.
final class AppleScriptMessenger: MessageSending {
    static let script = [
        "on run {theRecipient, theText}",
        "tell application \"Messages\"",
        "set theService to 1st account whose service type = iMessage",
        "send theText to participant theRecipient of theService",
        "end tell",
        "end run",
    ]

    static func arguments(text: String, recipient: String) -> [String] {
        script.flatMap { ["-e", $0] } + [recipient, text]
    }

    private let executable: String
    private let timeout: TimeInterval
    private let arguments: (String, String) -> [String]
    /// One at a time: a hand-off that hangs holds up the next one, it does not pile up beside it.
    private let queue = DispatchQueue(label: "com.simonaoancea.lid-awake.messages")

    init(executable: String = "/usr/bin/osascript", timeout: TimeInterval = 20,
         arguments: @escaping (String, String) -> [String] = AppleScriptMessenger.arguments) {
        self.executable = executable
        self.timeout = timeout
        self.arguments = arguments
    }

    func send(_ text: String, to recipient: String, completion: @escaping (MessageOutcome) -> Void) {
        queue.async {
            let outcome = self.run(self.arguments(text, recipient))
            DispatchQueue.main.async { completion(outcome) }
        }
    }

    private func run(_ arguments: [String]) -> MessageOutcome {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let errors = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errors
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do {
            try process.run()
        } catch {
            return .failed(error.localizedDescription)
        }
        if finished.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            if finished.wait(timeout: .now() + 2) == .timedOut { kill(process.processIdentifier, SIGKILL) }
            return .timedOut
        }
        if process.terminationStatus == 0 { return .handedOver }
        let said = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return .failed(said.isEmpty ? "osascript ended with status \(process.terminationStatus)" : String(said.prefix(300)))
    }
}

/// A dry run says what it would send.
final class PrintingMessenger: MessageSending {
    private let log: AppLog

    init(log: AppLog) {
        self.log = log
    }

    func send(_ text: String, to recipient: String, completion: @escaping (MessageOutcome) -> Void) {
        log.write("dry run: would send: \(text)")
        completion(.handedOver)
    }
}
