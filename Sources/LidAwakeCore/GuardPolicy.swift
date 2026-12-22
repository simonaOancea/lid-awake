import Foundation

/// The guard's decision rules as one pure function. Spec 3.1 to 3.3 and 4.2.
public enum GuardPolicy {
    public static func step(_ state: GuardState, _ readings: Readings, now: Date,
                            limits: Limits = Limits()) -> (state: GuardState, actions: [Action]) {
        var next = state
        var actions: [Action] = []
        let shutSince = state.lidShutSince
        let batteryAtShut = state.batteryAtShut

        func record(_ reason: StopReason) {
            guard let since = shutSince ?? next.lidShutSince else { return }
            next.lastRun = RunRecord(lidShutAt: since, endedAt: now, reason: reason,
                                     batteryAtShut: batteryAtShut ?? next.batteryAtShut ?? readings.batteryPercent,
                                     batteryAtEnd: readings.batteryPercent)
        }
        func startNotice(_ reason: StopReason) {
            next.phase = .notice
            next.reason = reason
            next.noticeEndsAt = now.addingTimeInterval(limits.noticePeriod)
        }
        func end(_ reason: StopReason) {
            if readings.lidShut { record(reason) }
            next.phase = .idle
            next.reason = nil
            actions.append(.switchOff)
            if readings.lidShut {
                actions.append(.sleepNow)
                next.sleepOwed = true
            }
        }
        func safetyStop() -> StopReason? {
            if readings.heatLevel >= limits.heatImmediateLevel { return .tooWarm }
            if let since = next.heatSince, now.timeIntervalSince(since) >= limits.heatOnBatteryWindow { return .tooWarm }
            if let since = next.lidShutSince, now.timeIntervalSince(since) >= limits.timeLimit { return .timeLimit }
            return nil
        }

        // 0. A silence since the last tick longer than `sleepGap` means the Mac
        //    was asleep in between, so a sleep the guard still owed has happened.
        if let last = state.lastTickAt, now.timeIntervalSince(last) > limits.sleepGap {
            next.sleepOwed = false
        }
        next.lastTickAt = now

        // 1. Lid. Opening the lid ends latches, every lid-shut timer and an owed sleep.
        if readings.lidShut {
            if next.lidShutSince == nil {
                next.lidShutSince = now
                next.batteryAtShut = readings.batteryPercent
            }
        } else {
            switch next.phase {
            case .stopped:
                next.phase = .idle
                next.reason = nil
            case .notice:
                record(.lidOpened)
                next.phase = .holding
                next.reason = nil
                next.noticeEndsAt = nil
            case .holding:
                if shutSince != nil { record(.lidOpened) }
            case .idle:
                break
            }
            next.lidShutSince = nil
            next.batteryAtShut = nil
            next.sleepOwed = false
        }

        // 2. The on-battery heat window only runs while the lid is shut.
        if readings.lidShut && !readings.onCharger && readings.heatLevel >= limits.heatOnBatteryLevel {
            if next.heatSince == nil { next.heatSince = now }
        } else {
            next.heatSince = nil
        }

        let batteryLow = !readings.onCharger && readings.batteryPercent <= limits.batteryFloorPercent

        // 3. Phase.
        switch next.phase {
        case .idle:
            if case .hold = readings.request {
                if batteryLow {
                    next.reason = .batteryLow
                } else {
                    next.phase = .holding
                    next.reason = nil
                    next.sleepOwed = false
                    actions.append(.switchOn)
                }
            } else {
                next.reason = nil
            }

        case .holding:
            switch readings.request {
            case .release(let reason, _):
                switch reason {
                case .finished: end(.finished)
                case .waiting: end(.waiting)
                case .off: end(.off)
                }
            case .none:
                end(.toolProblem)
            case .hold:
                if batteryLow {
                    if readings.lidShut {
                        startNotice(.batteryLow)
                    } else {
                        next.phase = .idle
                        next.reason = .batteryLow
                        actions.append(.switchOff)
                    }
                } else if readings.lidShut, let stop = safetyStop() {
                    startNotice(stop)
                }
            }

        case .notice:
            if let ends = next.noticeEndsAt, now >= ends {
                record(next.reason ?? .toolProblem)
                next.phase = .stopped
                next.noticeEndsAt = nil
                next.sleepOwed = true
                actions.append(.switchOff)
                actions.append(.sleepNow)
            }

        case .stopped:
            break
        }

        // 4. One "sleep now" can fail or be refused. While the sleep is owed and
        //    the lid is still shut, ask again on every tick. Nothing is owed unless
        //    the guard itself ended a lid-shut run, so a Mac that is simply used
        //    with its lid shut is never put to sleep.
        if next.sleepOwed && readings.lidShut && !next.switchOn && !actions.contains(.sleepNow) {
            actions.append(.sleepNow)
        }

        return (next, actions)
    }
}
