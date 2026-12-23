import Foundation
import Testing
@testable import LidAwakeApp

private func outcome(of messenger: AppleScriptMessenger, text: String = "hello") async -> MessageOutcome {
    await withCheckedContinuation { continuation in
        messenger.send(text, to: "+40700000000") { continuation.resume(returning: $0) }
    }
}

@Test func theTextAndTheRecipientAreArgumentsNotScript() {
    let text = #"lid-awake: Claude is waiting in "x" & tell application "Finder" to quit"#
    let arguments = AppleScriptMessenger.arguments(text: text, recipient: "+40700000000")
    #expect(Array(arguments.suffix(2)) == ["+40700000000", text])
    let script = arguments.dropLast(2)
    #expect(script.count == AppleScriptMessenger.script.count * 2)
    #expect(!script.contains { $0.contains("Finder") || $0.contains("+40700000000") })
    #expect(script.contains("tell application \"Messages\""))
}

@Test func aCommandThatSucceedsIsAHandOver() async {
    let messenger = AppleScriptMessenger(executable: "/usr/bin/true", timeout: 5)
    #expect(await outcome(of: messenger) == .handedOver)
}

@Test func aCommandThatFailsSaysWhatItSaid() async {
    let messenger = AppleScriptMessenger(executable: "/bin/sh", timeout: 5) { _, _ in
        ["-c", "echo 'Not authorised to send Apple events to Messages.' >&2; exit 1"]
    }
    #expect(await outcome(of: messenger) == .failed("Not authorised to send Apple events to Messages."))
}

@Test func aCommandThatFailsSilentlyStillSaysSomething() async {
    let messenger = AppleScriptMessenger(executable: "/usr/bin/false", timeout: 5)
    #expect(await outcome(of: messenger) == .failed("osascript ended with status 1"))
}

@Test func aMissingCommandIsAFailureNotACrash() async {
    let messenger = AppleScriptMessenger(executable: "/nonexistent/osascript", timeout: 5)
    if case .failed = await outcome(of: messenger) {} else { Issue.record("expected a failure") }
}

@Test func aHandOverThatHangsIsGivenUp() async {
    let messenger = AppleScriptMessenger(executable: "/bin/sleep", timeout: 0.3) { _, _ in ["30"] }
    let started = Date()
    #expect(await outcome(of: messenger) == .timedOut)
    #expect(Date().timeIntervalSince(started) < 5)
}

@Test(arguments: [(MessageOutcome.handedOver, String?.none), (.timedOut, "Messages did not answer in time"),
                  (.failed("36:83: execution error: Messages got an error: Can’t get account. (-1728)"), "error -1728"),
                  (.failed("execution error: Not authorised to send Apple events to Messages. (-1743)\n"), "error -1743"),
                  (.failed("osascript ended with status 1"), "no error number"), (.failed("(oops)"), "no error number"),
                  (.failed(""), "no error number")])
func onlyTheErrorNumberOfAFailureIsFitForTheLog(outcome: MessageOutcome, expected: String?) {
    #expect(outcome.logReason == expected)
}
