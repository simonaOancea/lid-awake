import Foundation

/// The three sounds. Spec 5.3.
public enum Sound: String, Equatable, Sendable, CaseIterable {
    /// A soft tick every ten seconds while the Mac is held awake with the lid shut.
    case tick
    /// One short falling tone: the work is finished, or a session waits for an answer.
    case finished
    /// Three sharper beeps: a safety stop.
    case stop
}

/// Everything the app reads on one tick.
public struct AppReadings: Equatable, Sendable {
    /// The menu's mode: On or Off.
    public var modeOn: Bool
    public var sessions: Sessions
    public var externalDisplay: Bool
    /// The guard's status file. Nil when it is missing or cannot be read.
    public var status: Status?
    public var soundsOn: Bool
    /// "Message my phone" is ticked and a recipient is set.
    public var messageOn: Bool

    public init(modeOn: Bool, sessions: Sessions, externalDisplay: Bool, status: Status?,
                soundsOn: Bool, messageOn: Bool) {
        self.modeOn = modeOn
        self.sessions = sessions
        self.externalDisplay = externalDisplay
        self.status = status
        self.soundsOn = soundsOn
        self.messageOn = messageOn
    }
}

/// What the app is asking the guard for.
public enum AppPhase: String, Equatable, Sendable {
    /// The mode is Off. No request is sent.
    case off
    /// On, nothing is working, nothing is asked.
    case idle
    /// At least one session is working: the hold request is kept fresh.
    case asking
    /// The last session stopped less than a minute ago: still holding.
    case grace
}

/// What the app remembers between ticks.
public struct AppState: Equatable, Sendable {
    public var phase: AppPhase = .idle
    /// The number of working sessions in the last hold request.
    public var count = 1
    public var graceEndsAt: Date? = nil
    public var lastRequest: Request? = nil
    public var lastRequestAt: Date? = nil
    public var lastTickSoundAt: Date? = nil
    /// The end of the notice period that was already announced, so one stop is announced once.
    public var announcedNoticeEndsAt: Date? = nil
    public var notes = RunNotes()
    /// The end of the last run whose summary was shown.
    public var lastSummaryFor: Date? = nil
    /// A safety stop the owner has not looked at yet. Cleared when the menu is opened.
    public var warning = false
    /// When the previous tick ran. A long silence since then means the Mac slept.
    public var lastTickAt: Date? = nil
    /// After a start or a wake the guard gets until this moment to report before it counts as missing.
    public var guardExcusedUntil: Date? = nil
    /// The last silence between ticks ended here. The Mac may have slept through it, so a status
    /// the guard wrote before this moment is not trusted to start a hold.
    public var statusNotBefore: Date? = nil
    /// Work is going on that is not held because it began with the lid already shut. Logged once.
    public var refused = false

    public init() {}
}

public enum AppEffect: Equatable, Sendable {
    case write(Request)
    case play(Sound)
    case send(String)
    case show(Summary)
    case log(String)
}

/// The menu bar icon. Spec 5.1.
public enum Icon: Equatable, Sendable {
    case off
    case idle
    /// Holding the Mac awake, with the number of working sessions.
    case holding(Int)
    case warning
}

public struct MenuModel: Equatable, Sendable {
    public var icon: Icon
    public var headline: String

    public init(icon: Icon, headline: String) {
        self.icon = icon
        self.headline = headline
    }
}

/// The app's decision rules as pure functions. Spec 3.1, 4.3 and section 5.
public enum AppPolicy {
    /// The hold request is rewritten this often. The guard's timeout is 30 seconds.
    public static let requestInterval: TimeInterval = 5
    /// How long the request outlives the last working session. Spec 3.1.
    public static let gracePeriod: TimeInterval = 60
    public static let tickSoundInterval: TimeInterval = 10
    /// A status file older than this means the guard is not running.
    public static let statusFreshFor: TimeInterval = 20
    /// A silence between two ticks longer than this means the Mac was asleep in between.
    public static let wakeGap: TimeInterval = 10
    /// After a start or a wake, the guard is not reported missing for this long.
    public static let guardExcuse: TimeInterval = 15
    /// The app ticks every second. A silence longer than this may have been a sleep.
    public static let sleepGap: TimeInterval = 3

    /// The status, if the guard wrote it recently enough to be believed.
    public static func fresh(_ status: Status?, now: Date) -> Status? {
        guard let status else { return nil }
        let age = now.timeIntervalSince(status.updatedAt)
        return (-statusFreshFor...statusFreshFor).contains(age) ? status : nil
    }

    public static func step(_ state: AppState, _ readings: AppReadings, now: Date,
                            timeZone: TimeZone) -> (state: AppState, effects: [AppEffect]) {
        var next = state
        var effects: [AppEffect] = []

        // 0. After a start or a wake the guard has not ticked yet. Give it a moment.
        if let last = state.lastTickAt {
            if now.timeIntervalSince(last) > wakeGap { next.guardExcusedUntil = now.addingTimeInterval(guardExcuse) }
        } else {
            next.guardExcusedUntil = now.addingTimeInterval(guardExcuse)
        }
        if let last = state.lastTickAt, now < last || now.timeIntervalSince(last) > sleepGap {
            next.statusNotBefore = now
        }
        next.lastTickAt = now

        let status = fresh(readings.status, now: now)
        // Lid shut in the guard's sense: closed, and no external display in use.
        // Without a believable status the lid counts as open, so nothing is played or sent.
        let lidShut = status.map { $0.lidClosed && !readings.externalDisplay } ?? false
        let working = readings.sessions.working.count
        let waiting = readings.sessions.waiting
        let ext = readings.externalDisplay

        // A hold never starts with the lid already shut: a Mac that went to sleep stays asleep
        // until the lid is opened. Spec 3.1. Only the guard knows where the lid is, so a hold
        // starts on its word alone, and only on what it wrote after the last possible sleep.
        // A hold the guard still has (the app was restarted) is not a new one.
        let sinceTheSilence = status.flatMap { known in
            next.statusNotBefore.map { known.updatedAt >= $0 } ?? true ? known : nil
        }
        let mayStart = sinceTheSilence.map { $0.phase == .holding || !lidShut } ?? false

        func write(_ request: Request) {
            effects.append(.write(request))
            next.lastRequest = request
            next.lastRequestAt = now
        }
        func hold() {
            let request = Request.hold(count: min(max(next.count, 1), 999), externalDisplay: ext)
            let due = next.lastRequestAt.map { now.timeIntervalSince($0) >= requestInterval || now < $0 } ?? true
            if due || request != next.lastRequest { write(request) }
        }

        // 1. What to ask the guard for.
        if !readings.modeOn {
            if next.phase == .asking || next.phase == .grace {
                write(.release(reason: .off, externalDisplay: ext))
            }
            next.phase = .off
            next.graceEndsAt = nil
        } else if working > 0 {
            if next.phase == .asking || next.phase == .grace || mayStart {
                next.phase = .asking
                next.count = working
                next.graceEndsAt = nil
                next.refused = false
                hold()
            } else {
                next.phase = .idle
                if sinceTheSilence != nil, !next.refused {
                    effects.append(.log("not holding: work began with the lid already shut working=\(working)"))
                    next.refused = true
                }
            }
        } else {
            next.refused = false
            switch next.phase {
            case .asking:
                next.phase = .grace
                next.graceEndsAt = now.addingTimeInterval(gracePeriod)
                next.notes.finishedAt = now
                next.notes.waitingIn = waiting.first?.name
                if lidShut {
                    if readings.soundsOn {
                        effects.append(.play(.finished))
                        next.lastTickSoundAt = now
                    }
                    if readings.messageOn {
                        effects.append(.send(waiting.isEmpty
                            ? Wording.finishedMessage(at: now, lidShutSince: status?.lidShutSince,
                                                      battery: status?.batteryPercent ?? 0, timeZone: timeZone)
                            : Wording.waitingMessage(in: waiting.first?.name)))
                    }
                }
                hold()
            case .grace:
                if let ends = next.graceEndsAt, now < ends {
                    hold()
                } else {
                    write(.release(reason: waiting.isEmpty ? .finished : .waiting, externalDisplay: ext))
                    next.phase = .idle
                    next.graceEndsAt = nil
                }
            case .idle, .off:
                next.phase = .idle
            }
        }
        if next.phase != state.phase {
            effects.append(.log("\(state.phase.rawValue) -> \(next.phase.rawValue)"
                                + " working=\(working) waiting=\(waiting.count) lid=\(lidShut ? "shut" : "open")"))
        }

        // 2. A safety stop: the guard gives fifteen seconds' notice. Announce it once.
        if let status, status.phase == .notice, let ends = status.noticeEndsAt, ends != next.announcedNoticeEndsAt {
            next.announcedNoticeEndsAt = ends
            next.notes.stillWorking = working
            if lidShut {
                if readings.soundsOn {
                    effects.append(.play(.stop))
                    next.lastTickSoundAt = now
                }
                if readings.messageOn, let reason = status.reason {
                    effects.append(.send(Wording.stopMessage(reason: reason, at: now, stillWorking: working,
                                                             timeZone: timeZone)))
                }
            }
        }

        // 3. The soft tick while the guard really holds the Mac awake with the lid shut.
        if lidShut {
            if readings.soundsOn, status?.phase == .holding,
               next.lastTickSoundAt.map({ now.timeIntervalSince($0) >= tickSoundInterval || now < $0 }) ?? true {
                effects.append(.play(.tick))
                next.lastTickSoundAt = now
            }
        } else {
            next.lastTickSoundAt = nil
        }

        // 4. The summary, once the lid is open again.
        if let status, !lidShut, let run = status.lastRun, run.endedAt > (next.lastSummaryFor ?? .distantPast) {
            var notes = next.notes
            if run.reason == .lidOpened { notes.stillWorking = working }
            let summary = Wording.summary(run, notes: notes, timeZone: timeZone)
            effects.append(.show(summary))
            next.lastSummaryFor = run.endedAt
            if summary.isSafetyStop { next.warning = true }
            next.notes = RunNotes()
        }

        return (next, effects)
    }

    public static func menu(_ state: AppState, _ readings: AppReadings, now: Date) -> MenuModel {
        var model = current(state, readings, now: now)
        if state.warning { model.icon = .warning }
        return model
    }

    private static func current(_ state: AppState, _ readings: AppReadings, now: Date) -> MenuModel {
        guard readings.modeOn else { return MenuModel(icon: .off, headline: "Off") }
        let working = readings.sessions.working.count

        guard let status = fresh(readings.status, now: now) else {
            if let until = state.guardExcusedUntil, now < until {
                return MenuModel(icon: .idle, headline: working > 0 ? Wording.working(working) : "On: nothing is working")
            }
            return MenuModel(icon: .warning, headline: "The guard is not running")
        }
        if status.phase == .notice || status.phase == .stopped {
            return MenuModel(icon: .warning, headline: "Stopped: \(Wording.words(for: status.reason ?? .toolProblem))")
        }
        switch state.phase {
        case .asking:
            if status.switchOn {
                // Closed at an external display the guard treats the lid as open. Say what that turns off.
                let atDisplay = status.lidClosed && readings.externalDisplay
                return MenuModel(icon: .holding(working),
                                 headline: atDisplay ? "Awake at a display: time and heat limits are off"
                                                     : "Awake: \(Wording.working(working))")
            }
            if status.reason == .batteryLow {
                return MenuModel(icon: .warning, headline: "Battery low: not holding the Mac awake")
            }
            return MenuModel(icon: .idle, headline: Wording.working(working))
        case .grace:
            let left = max(0, Int((state.graceEndsAt ?? now).timeIntervalSince(now).rounded(.up)))
            let what = readings.sessions.waiting.isEmpty ? "Claude finished" : "Claude is waiting for your answer"
            return MenuModel(icon: status.switchOn ? .holding(0) : .idle, headline: "\(what): releasing in \(left) s")
        case .idle, .off:
            return MenuModel(icon: .idle, headline: working > 0 ? Wording.working(working) : "On: nothing is working")
        }
    }
}
