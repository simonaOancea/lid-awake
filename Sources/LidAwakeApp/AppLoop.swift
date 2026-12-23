import Foundation
import LidAwakeCore

/// One app: reads, decides, acts, reports. Spec 4.3.
final class AppLoop {
    struct Configuration {
        var requestPath: String
        var statusPath: String
        /// Fixed in tests. Nil means the Mac's time zone at each tick.
        var timeZone: TimeZone? = nil
    }

    /// The detector runs this often. Everything else runs on every tick.
    static let scanInterval: TimeInterval = 5

    private let configuration: Configuration
    private let scanner: SessionScanner
    private let externalDisplay: () -> Bool
    private let describeDisplays: () -> String
    private let preferences: Preferences
    private let sounds: SoundPlaying
    private let messenger: MessageSending
    private let log: AppLog
    private let present: (Summary) -> Void
    private let writer: RequestWriter

    private(set) var state = AppState()
    private(set) var menu = MenuModel(icon: .idle, headline: "Starting")
    private var sessions = Sessions()
    private var lastScanAt: Date?
    private var lastExternalDisplay: Bool?
    private var lastDisplays: String?
    private var disagreeing = Set<Int32>()
    private var requestWriteFailed = false

    init(configuration: Configuration, scanner: SessionScanner, externalDisplay: @escaping () -> Bool,
         describeDisplays: @escaping () -> String = { "" }, preferences: Preferences, sounds: SoundPlaying, messenger: MessageSending, log: AppLog,
         now: Date = Date(), present: @escaping (Summary) -> Void) {
        self.configuration = configuration
        self.scanner = scanner
        self.externalDisplay = externalDisplay
        self.describeDisplays = describeDisplays
        self.preferences = preferences
        self.sounds = sounds
        self.messenger = messenger
        self.log = log
        self.present = present
        writer = RequestWriter(path: configuration.requestPath)
        // A run that ended before this app first started is not news.
        state.lastSummaryFor = preferences.lastSummaryFor ?? now
    }

    func tick(now: Date = Date()) {
        if lastScanAt.map({ now.timeIntervalSince($0) >= Self.scanInterval || now < $0 }) ?? true {
            sessions = scanner.scan(now: now)
            lastScanAt = now
            let current = Set(sessions.disagreeing.map(\.pid))
            for session in sessions.disagreeing where !disagreeing.contains(session.pid) {
                log.write("\(session.name) (\(session.pid)) has said busy for ten minutes without caffeinate;"
                          + " still counted as working", now: now)
            }
            disagreeing = current
        }

        // An external display switches the guard's lid-shut rules off, so the log
        // keeps what macOS listed every time that changes.
        let external = externalDisplay()
        let displays = describeDisplays()
        if external != lastExternalDisplay || displays != lastDisplays {
            log.write("external display: \(external ? "in use" : "none")" + (displays.isEmpty ? "" : " [\(displays)]"),
                      now: now)
            lastExternalDisplay = external
            lastDisplays = displays
        }

        let status = FileManager.default.contents(atPath: configuration.statusPath).flatMap(StatusFile.decode)
        let readings = AppReadings(modeOn: preferences.modeOn, sessions: sessions, externalDisplay: external,
                                   status: status, soundsOn: preferences.soundsOn,
                                   messageOn: preferences.messageOn && Preferences.isUsable(recipient: preferences.recipient))
        let (next, effects) = AppPolicy.step(state, readings, now: now,
                                             timeZone: configuration.timeZone ?? TimeZone.current)
        state = next

        for effect in effects {
            switch effect {
            case .write(let request):
                do {
                    try writer.write(request)
                    requestWriteFailed = false
                } catch {
                    // Without the guard's folder there is nowhere to ask. The menu
                    // says the guard is missing; the next due request tries again.
                    if !requestWriteFailed { log.write("cannot write the request: \(error)", now: now) }
                    requestWriteFailed = true
                }
            case .play(let sound):
                // The tick is too frequent to log. The other two mark a moment worth finding later.
                if sound != .tick { log.write("sound: \(sound.rawValue)", now: now) }
                sounds.play(sound)
            case .send(let text):
                send(text)
            case .show(let summary):
                preferences.lastSummaryFor = summary.endedAt
                preferences.lastRunLine = summary.menuLine
                log.write("summary: \(summary.lines.joined(separator: " "))", now: now)
                present(summary)
            case .log(let line):
                log.write(line, now: now)
            }
        }
        menu = AppPolicy.menu(state, readings, now: now)
    }

    /// The owner opened the menu, so a safety stop has been seen.
    func acknowledgeWarning(now: Date = Date()) {
        state.warning = false
        tick(now: now)
    }

    /// Hands a text to Messages and logs what became of it.
    func send(_ text: String, completion: ((MessageOutcome) -> Void)? = nil) {
        let log = self.log
        messenger.send(text, to: preferences.recipient) { outcome in
            // The recipient must never reach the log, and a failure's own words can contain it.
            if let reason = outcome.logReason {
                log.write("message not sent (\(reason)): \(text)")
            } else {
                log.write("message handed to Messages: \(text)")
            }
            completion?(outcome)
        }
    }

    /// On quitting, a request the app leaves behind would hold the Mac for
    /// another thirty seconds and end as a tool problem. Say so instead.
    func shutdown(now: Date = Date()) {
        guard state.phase == .asking || state.phase == .grace else { return }
        try? writer.write(.release(reason: .off, externalDisplay: lastExternalDisplay ?? false))
        log.write("quitting; request released", now: now)
        state.phase = .off
    }
}
