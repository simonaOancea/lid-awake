import Foundation

/// The safety limits the guard enforces. The defaults are the values in the
/// spec, section 3.2. The guard can override three of them from its
/// start-up arguments.
public struct Limits: Equatable, Sendable {
    /// On battery, at or below this charge the switch stays off.
    public var batteryFloorPercent = 20
    /// Lid shut, at or above this heat level: stop at once, on any power.
    public var heatImmediateLevel = 2
    /// Lid shut on battery, at or above this heat level for `heatOnBatteryWindow`: stop.
    public var heatOnBatteryLevel = 1
    public var heatOnBatteryWindow: TimeInterval = 180
    /// Longest a single lid-shut run may last.
    public var timeLimit: TimeInterval = 7200
    /// A request older than this counts as no request.
    public var requestTimeout: TimeInterval = 30
    /// How long the switch stays on after a safety stop fires, so the app can report it.
    public var noticePeriod: TimeInterval = 15
    /// A silence between two ticks longer than this means the Mac was asleep in between.
    public var sleepGap: TimeInterval = 30

    public init() {}
}
