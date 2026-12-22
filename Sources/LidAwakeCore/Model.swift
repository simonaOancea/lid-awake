import Foundation

/// Why the app released its request. Spec 3.3, the reasons decided by the app.
public enum ReleaseReason: String, Codable, Sendable, CaseIterable {
    case finished, waiting, off
}

/// What the app is asking for, as read from the request file. Spec 4.4.
public enum Request: Equatable, Sendable {
    case hold(count: Int, externalDisplay: Bool)
    case release(reason: ReleaseReason, externalDisplay: Bool)
    /// No request file, or one that is stale, unreadable or unparsable.
    case none

    /// The display state the app reported, when there is a request to carry it.
    public var externalDisplay: Bool? {
        switch self {
        case .hold(_, let externalDisplay), .release(_, let externalDisplay): return externalDisplay
        case .none: return nil
        }
    }
}

/// Everything the guard reads on one tick.
public struct Readings: Equatable, Sendable {
    public var request: Request
    public var lidClosed: Bool
    public var externalDisplay: Bool
    public var onCharger: Bool
    public var batteryPercent: Int
    /// macOS heat level: 0 nominal, 1 fair, 2 serious, 3 critical.
    public var heatLevel: Int

    public init(request: Request, lidClosed: Bool, externalDisplay: Bool,
                onCharger: Bool, batteryPercent: Int, heatLevel: Int) {
        self.request = request
        self.lidClosed = lidClosed
        self.externalDisplay = externalDisplay
        self.onCharger = onCharger
        self.batteryPercent = batteryPercent
        self.heatLevel = heatLevel
    }

    /// Spec 3.2: while an external display is in use the guard treats the lid as open.
    public var lidShut: Bool { lidClosed && !externalDisplay }
}

public enum Phase: String, Codable, Sendable {
    case idle, holding, notice, stopped
}

/// Why a lid-shut run ended, or why the switch is being kept off. Spec 3.3.
public enum StopReason: String, Codable, Sendable {
    case finished, waiting, off
    case tooWarm, batteryLow, timeLimit, toolProblem, lidOpened
}

/// One finished lid-shut run, kept for the lid-open summary.
public struct RunRecord: Codable, Equatable, Sendable {
    public var lidShutAt: Date
    public var endedAt: Date
    public var reason: StopReason
    public var batteryAtShut: Int
    public var batteryAtEnd: Int

    public init(lidShutAt: Date, endedAt: Date, reason: StopReason, batteryAtShut: Int, batteryAtEnd: Int) {
        self.lidShutAt = lidShutAt
        self.endedAt = endedAt
        self.reason = reason
        self.batteryAtShut = batteryAtShut
        self.batteryAtEnd = batteryAtEnd
    }
}

/// What the guard remembers between ticks.
public struct GuardState: Equatable, Sendable {
    public var phase: Phase = .idle
    /// In `notice` and `stopped`: the safety stop that fired. In `idle`: set
    /// only when the battery rule is what keeps the switch off.
    public var reason: StopReason? = nil
    /// When the lid was first seen shut. Nil while the lid is open.
    public var lidShutSince: Date? = nil
    public var batteryAtShut: Int? = nil
    /// Start of the current unbroken on-battery heat window.
    public var heatSince: Date? = nil
    public var noticeEndsAt: Date? = nil
    public var lastRun: RunRecord? = nil
    /// The guard told the Mac to sleep and has not yet seen it happen. While
    /// this is set and the lid stays shut, the guard asks again on every tick.
    public var sleepOwed = false
    /// When the previous tick ran. A long silence since then means the Mac slept.
    public var lastTickAt: Date? = nil

    public init() {}

    public var switchOn: Bool { phase == .holding || phase == .notice }
}

public enum Action: Equatable, Sendable {
    case switchOn, switchOff, sleepNow
}
