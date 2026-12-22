import Foundation
import LidAwakeCore

enum GuardMain {
    static func run() -> Never {
        let arguments: Arguments
        do {
            arguments = try Arguments.parse(Array(CommandLine.arguments.dropFirst()), currentUID: getuid())
        } catch {
            fail("lid-awake-guard: \(error)", code: 64)
        }
        if !arguments.dryRun && getuid() != 0 {
            fail("lid-awake-guard: must run as root, or with --dry-run", code: 77)
        }

        let log = GuardLog(path: arguments.dryRun ? nil : Arguments.installedLogPath)
        let paths: RunDirectory.Paths
        do {
            paths = try RunDirectory.prepare(arguments.runDirectory, ownerUID: arguments.ownerUID,
                                             changeOwner: !arguments.dryRun)
        } catch {
            log.write("cannot prepare \(arguments.runDirectory): \(error)")
            exit(73)
        }

        let sensors: Sensors = arguments.fake.map { FakeSensors($0) } ?? SystemSensors()
        let sleepSwitch: SleepSwitch = arguments.dryRun ? DryRunSwitch(log: log) : PmsetSwitch(log: log)
        let loop = GuardLoop(
            configuration: .init(requestPath: paths.request, statusPath: paths.status,
                                 ownerUID: arguments.ownerUID, limits: arguments.limits),
            sensors: sensors, sleepSwitch: sleepSwitch, log: log)
        if arguments.dryRun {
            log.write("dry run; write requests to \(paths.request); status is at \(paths.status)")
        }

        // Ticks and signals share one serial queue, so a shutdown can never
        // interleave with a tick and leave the switch on.
        let queue = DispatchQueue(label: "com.simonaoancea.lid-awake.guard")
        var signalSources: [DispatchSourceSignal] = []
        for number in [SIGTERM, SIGINT] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: queue)
            source.setEventHandler {
                loop.stop()
                exit(0)
            }
            source.resume()
            signalSources.append(source)
        }

        queue.sync { loop.start() }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .seconds(5), leeway: .milliseconds(500))
        timer.setEventHandler { loop.tick() }
        timer.resume()

        withExtendedLifetime((signalSources, timer)) {
            dispatchMain()
        }
    }

    private static func fail(_ message: String, code: Int32) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(code)
    }
}
