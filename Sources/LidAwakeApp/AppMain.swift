import AppKit
import LidAwakeCore

enum AppMain {
    static func run() -> Never {
        let arguments: AppArguments
        do {
            arguments = try AppArguments.parse(Array(CommandLine.arguments.dropFirst()), home: NSHomeDirectory())
        } catch {
            FileHandle.standardError.write(Data("lid-awake: \(error)\n".utf8))
            exit(64)
        }
        let application = NSApplication.shared
        // A menu bar app: no Dock icon, no main window.
        application.setActivationPolicy(.accessory)
        let delegate = AppDelegate(arguments: arguments)
        application.delegate = delegate
        withExtendedLifetime(delegate) {
            application.run()
        }
        exit(0)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let arguments: AppArguments
    private var loop: AppLoop?
    private var menuBar: MenuBar?
    private var timer: Timer?
    private var activity: NSObjectProtocol?
    private var terminationSource: DispatchSourceSignal?

    init(arguments: AppArguments) {
        self.arguments = arguments
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let logPath = NSHomeDirectory() + "/Library/Logs/lid-awake.log"
        let log = AppLog(path: arguments.dryRun ? nil : logPath)
        if !arguments.dryRun && anotherCopyIsRunning() {
            // Two copies would show every summary twice and could ask for different things.
            log.write("another copy is already running; leaving")
            exit(0)
        }

        // macOS slows the timers of an app that shows no window. The request
        // has to stay fresh, so the app says it is doing something that matters.
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                         reason: "Keeping the hold request fresh")

        let suite = Preferences.installedSuite + (arguments.dryRun ? ".dry-run" : "")
        let preferences = Preferences(suite: suite)
        let messenger: MessageSending = arguments.dryRun ? PrintingMessenger(log: log) : AppleScriptMessenger()
        let loop = AppLoop(
            configuration: .init(requestPath: arguments.requestPath, statusPath: arguments.statusPath),
            scanner: SessionScanner(directory: arguments.sessionsDirectory),
            externalDisplay: Displays.externalInUse, describeDisplays: Displays.describe, preferences: preferences,
            sounds: SystemSounds(), messenger: messenger, log: log,
            present: { [weak self] summary in self?.menuBar?.present(summary) })
        self.loop = loop
        menuBar = MenuBar(
            preferences: preferences, logPaths: [logPath, "/var/log/lid-awake.log"],
            actions: .init(
                changed: { [weak self] in self?.tick() },
                opened: { [weak self] in
                    self?.loop?.acknowledgeWarning()
                    self?.refreshMenu()
                },
                sendTestMessage: { [weak self] completion in
                    self?.loop?.send(Wording.testMessage, completion: completion)
                }))
        log.write(arguments.dryRun ? "started; dry run, meeting the guard in \(arguments.runDirectory)" : "started")

        // Common modes: the timer also fires while the menu or a dialog is open.
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        tick()

        // launchd stops the app with a termination signal, which skips
        // `applicationWillTerminate`. Release the request there too.
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { [weak self] in
            self?.loop?.shutdown()
            exit(0)
        }
        source.resume()
        terminationSource = source
    }

    func applicationWillTerminate(_ notification: Notification) {
        loop?.shutdown()
    }

    private func tick() {
        loop?.tick()
        refreshMenu()
    }

    private func refreshMenu() {
        if let loop { menuBar?.update(loop.menu) }
    }

    private func anotherCopyIsRunning() -> Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: Preferences.installedSuite)
            .contains { $0.processIdentifier != getpid() }
    }
}
