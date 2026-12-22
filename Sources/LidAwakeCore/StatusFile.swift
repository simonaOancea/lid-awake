import Foundation

/// What the guard publishes after every tick. Spec 4.4.
public struct Status: Codable, Equatable, Sendable {
    public var v: Int
    public var phase: Phase
    public var switchOn: Bool
    public var reason: StopReason?
    public var lidClosed: Bool
    public var externalDisplay: Bool
    public var lidShutSince: Date?
    public var onCharger: Bool
    public var batteryPercent: Int
    public var heatLevel: Int
    public var noticeEndsAt: Date?
    public var lastRun: RunRecord?
    public var updatedAt: Date

    public init(state: GuardState, readings: Readings, now: Date) {
        v = StatusFile.version
        phase = state.phase
        switchOn = state.switchOn
        reason = state.reason
        lidClosed = readings.lidClosed
        externalDisplay = readings.externalDisplay
        lidShutSince = state.lidShutSince
        onCharger = readings.onCharger
        batteryPercent = readings.batteryPercent
        heatLevel = readings.heatLevel
        noticeEndsAt = state.noticeEndsAt
        lastRun = state.lastRun
        updatedAt = now
    }
}

public enum StatusFile {
    public static let version = 1

    public static func encode(_ status: Status) -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        // Status holds only strings, numbers, booleans and dates, so encoding cannot fail.
        return (try? encoder.encode(status)) ?? Data("{}".utf8)
    }

    /// Nil when the data is not a status of the version this build understands.
    public static func decode(_ data: Data) -> Status? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let status = try? decoder.decode(Status.self, from: data), status.v == version else { return nil }
        return status
    }
}
