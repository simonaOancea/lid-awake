import Foundation
import Testing
@testable import LidAwakeApp

@Test func theInstalledAppTalksToTheInstalledGuard() throws {
    let arguments = try AppArguments.parse([], home: "/Users/someone")
    #expect(arguments.dryRun == false)
    #expect(arguments.requestPath == "/var/run/lid-awake/request/hold")
    #expect(arguments.statusPath == "/var/run/lid-awake/status.json")
    #expect(arguments.sessionsDirectory == "/Users/someone/.claude/sessions")
}

@Test func aDryRunMeetsTheDryRunGuardInItsDefaultFolder() throws {
    let arguments = try AppArguments.parse(["--dry-run"], home: "/Users/someone")
    #expect(arguments.dryRun)
    #expect(arguments.runDirectory == NSTemporaryDirectory() + "lid-awake-dry-run")
    #expect(arguments.sessionsDirectory == "/Users/someone/.claude/sessions")
}

@Test func aDryRunCanBePointedElsewhere() throws {
    let arguments = try AppArguments.parse(["--dry-run", "--run-dir", "/tmp/x", "--sessions-dir", "/tmp/s"],
                                           home: "/Users/someone")
    #expect(arguments.requestPath == "/tmp/x/request/hold")
    #expect(arguments.sessionsDirectory == "/tmp/s")
}

@Test(arguments: [["--run-dir", "/tmp/x"], ["--sessions-dir", "/tmp/s"], ["--verbose"], ["--dry-run", "--run-dir"]])
func whatTheInstalledAppMustNotAcceptIsRefused(arguments: [String]) {
    #expect(throws: AppArgumentError.self) { try AppArguments.parse(arguments, home: "/Users/someone") }
}
