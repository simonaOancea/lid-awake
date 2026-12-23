import Foundation

/// What the app noticed during a lid-shut run that the guard cannot know.
public struct RunNotes: Equatable, Sendable {
    /// When the last session stopped working: the start of the grace period.
    public var finishedAt: Date?
    /// The session that was waiting for an answer at that moment.
    public var waitingIn: String?
    /// How many sessions were working when the run was cut short.
    public var stillWorking: Int?

    public init(finishedAt: Date? = nil, waitingIn: String? = nil, stillWorking: Int? = nil) {
        self.finishedAt = finishedAt
        self.waitingIn = waitingIn
        self.stillWorking = stillWorking
    }
}

/// The lid-open summary for one run. Spec 5.2.
public struct Summary: Equatable, Sendable {
    /// When the run ended. This is what tells one run from the next.
    public var endedAt: Date
    /// The two lines of the panel.
    public var lines: [String]
    /// The short form kept in the menu after "Last lid-shut run:".
    public var menuLine: String
    public var isSafetyStop: Bool

    public init(endedAt: Date, lines: [String], menuLine: String, isSafetyStop: Bool) {
        self.endedAt = endedAt
        self.lines = lines
        self.menuLine = menuLine
        self.isSafetyStop = isSafetyStop
    }
}

/// Every text the owner reads. Spec section 5.
public enum Wording {
    public static func clock(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    public static func duration(_ seconds: TimeInterval) -> String {
        let whole = max(0, Int(seconds.rounded()))
        if whole < 60 { return "\(whole) s" }
        let minutes = Int((Double(whole) / 60).rounded())
        if minutes < 60 { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest) min"
    }

    public static func words(for reason: StopReason) -> String {
        switch reason {
        case .finished: return "finished"
        case .waiting: return "waiting for your answer"
        case .off: return "switched off"
        case .tooWarm: return "too warm"
        case .batteryLow: return "battery low"
        case .timeLimit: return "time limit"
        case .toolProblem: return "tool problem"
        case .lidOpened: return "lid opened"
        }
    }

    public static func working(_ count: Int) -> String {
        count == 1 ? "1 session working" : "\(count) sessions working"
    }

    public static func stillWorking(_ count: Int) -> String {
        count == 1 ? "1 session was still working." : "\(count) sessions were still working."
    }

    public static func summary(_ run: RunRecord, notes: RunNotes, timeZone: TimeZone) -> Summary {
        let awake = duration(run.endedAt.timeIntervalSince(run.lidShutAt))
        let first = "Lid shut \(clock(run.lidShutAt, timeZone: timeZone)) – \(clock(run.endedAt, timeZone: timeZone))."
            + " Awake \(awake)."
        let battery = "Battery \(run.batteryAtShut)% → \(run.batteryAtEnd)%."
        let still = notes.stillWorking.flatMap { $0 > 0 ? stillWorking($0) : nil }

        let second: String
        let short: String
        var isSafetyStop = false
        switch run.reason {
        case .finished:
            if let at = notes.finishedAt {
                second = "Claude finished at \(clock(at, timeZone: timeZone)). \(battery)"
                short = "Claude finished \(clock(at, timeZone: timeZone))"
            } else {
                second = "Claude finished. \(battery)"
                short = "Claude finished"
            }
        case .waiting:
            second = "Claude is waiting for your answer\(notes.waitingIn.map { " in \($0)" } ?? ""). \(battery)"
            short = "waiting for your answer"
        case .off:
            second = "lid-awake was switched off. \(battery)"
            short = "switched off"
        case .lidOpened:
            second = (still.map { "You opened the lid. \($0)" } ?? "You opened the lid before the Mac slept.")
                + " \(battery)"
            short = "lid opened"
        case .tooWarm, .batteryLow, .timeLimit:
            isSafetyStop = true
            second = "Stopped: \(words(for: run.reason))." + (still.map { " \($0)" } ?? "")
            short = "stopped: \(words(for: run.reason))"
        case .toolProblem:
            isSafetyStop = true
            second = "Stopped: tool problem. The app stopped answering the guard."
            short = "stopped: tool problem"
        }
        return Summary(endedAt: run.endedAt, lines: [first, second], menuLine: "\(awake), \(short)",
                       isSafetyStop: isSafetyStop)
    }

    // MARK: Messages. Spec 5.4.

    public static func finishedMessage(at: Date, lidShutSince: Date?, battery: Int, timeZone: TimeZone) -> String {
        let after = lidShutSince.map { " after \(duration(at.timeIntervalSince($0)))" } ?? ""
        return "lid-awake: Claude finished at \(clock(at, timeZone: timeZone))\(after)."
            + " Mac is going to sleep. Battery \(battery)%."
    }

    public static func waitingMessage(in name: String?) -> String {
        "lid-awake: Claude is waiting for your answer\(name.map { " in \($0)" } ?? ""). Mac sleeps in 1 min."
    }

    public static func stopMessage(reason: StopReason, at: Date, stillWorking count: Int, timeZone: TimeZone) -> String {
        "lid-awake: stopped at \(clock(at, timeZone: timeZone)), \(words(for: reason))."
            + (count > 0 ? " \(stillWorking(count))" : "")
    }

    public static let testMessage = "lid-awake: test message. Stop reports will arrive here."
}
