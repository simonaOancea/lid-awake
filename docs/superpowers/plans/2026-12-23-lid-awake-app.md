# lid-awake App Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build and install the menu bar app that notices Claude Code working, asks the installed guard to hold the Mac awake, and reports with a menu bar icon, a lid-open summary, sounds and an iMessage.

**Architecture:** The app's decisions are two pure functions in `LidAwakeCore` (session rules, app policy) plus the wording. A thin AppKit shell (`LidAwakeApp`, product `lid-awake`) reads the session records, the process list and the guard's status file once a second, calls the policy, and carries out its effects: write the request, play a sound, hand a message to Messages, show the summary. The guard is not changed.

**Tech Stack:** Swift 6.3 compiler in Swift 5 language mode, Swift Package Manager, Swift Testing, AppKit, CoreGraphics, libproc, `osascript`, `launchd`, Make. Command line tools only, no Xcode, no third-party packages.

**Spec:** `docs/superpowers/specs/2026-12-22-lid-awake-design.md`

**Scope:** Spec build steps 4 to 7 (detector, requester, menu; summary; sounds; iMessage), the app half of install and uninstall, the lid tests of section 7 that need the app, and the heat log that the guard plan deferred.

**How the code in this plan was checked:** every Swift file and script below was written, compiled and run in a scratch copy of the repository on the target Mac before being pasted here. The full suite (223 tests: the guard's 98 plus 125 new) passed there. `tools/dry-run-together.sh` ran the real app against the dry-run guard and passed, and the menu and the summary panel were photographed and looked at. Not run beforehand: anything needing the installed app, a closed lid, the owner's password or the Messages permission, which is Tasks 11, 13, 14 and 15; and the one-file stand-in for `AppMain` in Task 4, which was compiled on its own.

## Global Constraints

- macOS 14 or later; developed and tested on macOS 27, Apple silicon.
- Swift tools version 6.0 with `swiftLanguageModes: [.v5]`.
- Build and test with the command line tools only. `make test` is the only supported way to run tests.
- No third-party dependencies. No prebuilt binaries. No audio files: the sounds are generated in code.
- **The guard's Swift code is not changed by this plan.** The guard that is installed stays the guard that was reviewed.
- Files the app and the guard share (spec 4.4): request `/var/run/lid-awake/request/hold`, one line, `v1 hold <count> [ext]` or `v1 release <finished|waiting|off> [ext]`; status `/var/run/lid-awake/status.json`.
- App files: `~/Applications/lid-awake.app`, login item `~/Library/LaunchAgents/com.simonaoancea.lid-awake.plist`, log `~/Library/Logs/lid-awake.log`, preferences in the defaults domain `com.simonaoancea.lid-awake`.
- Timing (spec 3.1, 4.3, 5.3, 5.4): detector every 5 s; hold request rewritten every 5 s; grace period 60 s; tick sound every 10 s; message hand-off given up after 20 s. Guard side, unchanged: request timeout 30 s, notice period 15 s, tick 5 s.
- Sounds play only while the lid is shut and "Sounds" is ticked. The app never changes the volume or the output device.
- A message is sent only when the lid is shut, "Message my phone" is ticked and a recipient is set. One per stop. None for "tool problem". No retry.
- The summary and message texts are the ones in spec 5.2 and 5.4, word for word.
- **The recipient is private.** It lives in the owner's defaults only. It never appears in the repository, in a commit, in a log line or in this plan.
- **Commits:** one commit per task, pushed to `origin main` in the same step. Every commit message ends with the line `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`.
- **OWNER steps:** steps marked **OWNER** need the owner's hands on the lid, her password, or her click in a macOS dialog. The agent does not run `sudo`. OWNER steps are given to her one at a time, each with the exact command and what to expect.
- License MIT. Do not add credits or references to other projects in code, README or commit messages unless the owner asks for them.

## Carried over from the guard review

| Item from the review | Where it lands |
|---|---|
| The app must write the request to a second file and rename it | Task 5 |
| A status file with an old `updatedAt` means "guard not running" | Task 3 (`statusFreshFor`, 20 s), shown in the menu |
| Repeat a safety-stop lid test that captures the latch release | Task 13, check B |
| Run the heat log before first use in a bag | Task 14 |
| `make install-guard` can print an old guard's status as its success check | Task 11: the old status file is removed before the new guard starts |
| Should the guard leave `disablesleep` alone when lid-awake is Off? | **Not changed here.** It would change guard code. It stays in the README as a known limit and is the owner's to revisit |
| A guard crash with the lid shut and no app is not recovered | **Not changed here**, for the same reason. With the app running the guard is asked again within 5 s of restarting. Stays in the README |
| The other deferred minor findings (start-up order, tick time limit, status on stop, log write error, clock step, links, dry-run permissions, battery test) | Not touched. All are in guard code |

## Facts this plan relies on, checked on the target Mac on 23 Dec 2026

- **Status values.** Claude Code 2.1.322 writes `status` as `busy`, `idle` or `waiting`. `busy` and `idle` were observed in `~/.claude/sessions/*.json`. `waiting` was read from the program's own text: `status:"waiting"` with a `waitingFor` field (a permission prompt, a question, a sandbox request, an open dialog). It has not been observed live yet; Task 13 check A does that.
- **Long tool calls.** A session stayed `busy`, with `statusUpdatedAt` unchanged, through a 12-second tool call. Longer stretches are not yet proven: a sampler that logs every change of a session's record runs while this plan is executed, and Task 12 records what it saw.
- **`caffeinate`.** A working session has a `caffeinate -i -t 300` child whose parent is the session's process.
- **Process start.** The record's `procStart` is the output of `LC_ALL=C TZ=UTC ps -o lstart= -p <pid>`, for example `Wed Dec 23 06:37:07 2026`: C locale, UTC, day number padded with a space. The kernel reports the same second through `proc_pidinfo`.
- **No signing identity.** `security find-identity -p codesigning` finds none, so the app is signed ad hoc and macOS asks again for the Messages permission after every rebuild.

## Where this plan adds to the spec

These are the author's additions, not yet the owner's decisions. Task 12 writes them into the spec so the two agree; each can be reverted on its own.

1. **The app takes the lid state from the guard's status file**, not from the hardware. One source of truth, and the dry-run guard's made-up lid drives the app too.
2. **A process is matched to its record** by `procStart` when that can be read, otherwise by "started no later than the session did".
3. **A record caught half-written keeps its last value for 15 s.** Otherwise one unreadable moment plays the finished tone and sends the message early.
4. **The first tick plays as soon as the guard reports holding with the lid shut**, so shutting the lid is answered within a few seconds.
5. **Two more menu items:** "Message recipient…" and "Send a test message". The second matters: macOS asks for the Messages permission on the first send, and that must happen at the desk, not with the lid shut.
6. **Quit and Off write `release off` once**, so the guard ends the hold at once instead of timing out as a tool problem.
7. **The summary panel returns until clicked.** macOS can close it while it rearranges the menu bar after a wake.
8. **The icon** is the system's cup-and-saucer symbol: outline when idle, dimmed when Off, filled with the session count while holding, a warning triangle after a safety stop.
9. **A second copy of the app exits at once.**

## Review Focus

Conditions the spec implies that are easy to miss. Each has a test in the task that owns the code.

1. **A session record read while Claude Code is rewriting it.** Expected: the session keeps counting as working; no early tone or message. Test: `aRecordCaughtHalfWrittenKeepsItsLastValue` (Task 6).
2. **A status file that is hours old right after a wake, or missing because the guard is not installed.** Expected: the app does not claim to hold, plays and sends nothing, and does not flash "guard not running" in the first seconds after a wake. Tests: `anOldStatusIsNotBelieved`, `afterAWakeTheGuardIsNotReportedMissingAtOnce` (Task 3), `aStatusFileThatIsNotAStatusCountsAsNoGuard` (Task 9).
3. **The request folder is missing, or appears later.** Expected: the app keeps running, says so once in its log, and the next due request lands. Test: `withoutTheGuardsFolderTheAppCarriesOnAndSaysSoOnce` (Task 9).
4. **Messages never answers**, for example because its permission dialog is waiting behind a shut lid. Expected: the hand-off is given up after 20 s and the loop is not held up. Test: `aHandOverThatHangsIsGivenUp` (Task 8).
5. **A folder name with quotes or AppleScript in it ends up in a message.** Expected: it is sent as text and changes nothing. Test: `theTextAndTheRecipientAreArgumentsNotScript` (Task 8).

Also covered: a process id reused by another program (Task 1), a grace period that outlived a sleep and a clock set back (Task 3), a run that ended before the app was first started (Task 9), and Claude Code's key files, which sit next to the records and are never opened (Task 6).

---

## File Structure

```
Package.swift                                   modified: app target and its tests
Makefile                                        modified: dry-run-app, app, install-app, uninstall-app, install, uninstall
README.md                                       modified: the app, how to install, what to know
docs/lid-test-results.md                        modified: what was measured with the app
docs/superpowers/specs/2026-12-22-lid-awake-design.md   modified: the nine additions above
support/make-app.sh                             assembles and signs lid-awake.app
support/make-agent-plist.sh                     writes the login item
tools/dry-run-together.sh                       runs dry-run guard and dry-run app against a made-up session
tools/app-lid-check.sh                          watches a lid check of the installed app
tools/heat-load.sh                              loads every core for the heat log
Sources/LidAwakeCore/SessionRules.swift         session records + process list -> working and waiting sessions
Sources/LidAwakeCore/Wording.swift              the summary and message texts
Sources/LidAwakeCore/AppPolicy.swift            the app's decisions, one pure function, and the menu model
Sources/LidAwakeApp/main.swift                  one line: AppMain.run()
Sources/LidAwakeApp/AppMain.swift               wiring, timer, signals
Sources/LidAwakeApp/AppArguments.swift          start-up arguments
Sources/LidAwakeApp/Preferences.swift           the owner's choices, in defaults
Sources/LidAwakeApp/AppLog.swift                append-only log with a size cap
Sources/LidAwakeApp/RequestWriter.swift         writes the request by rename
Sources/LidAwakeApp/ProcessList.swift           the running processes, from the kernel
Sources/LidAwakeApp/SessionScanner.swift        reads the session records, applies the rules
Sources/LidAwakeApp/Tones.swift                 the three sounds as samples, and the player
Sources/LidAwakeApp/Messenger.swift             hands a text to Messages with a time limit
Sources/LidAwakeApp/AppLoop.swift               one tick: read, decide, act, report
Sources/LidAwakeApp/Displays.swift              is an external display in use
Sources/LidAwakeApp/MenuBar.swift               status item, menu, summary panel
Tests/LidAwakeCoreTests/*.swift                 one new test file per new core file
Tests/LidAwakeAppTests/*.swift                  one test file per app file that has logic, plus one helper
```

Test counts after each task, as printed by `make test` in its last line: Task 1: 117. Task 2: 132. Task 3: 175. Task 4: 182. Task 5: 188. Task 6: 196. Task 7: 201. Task 8: 207. Task 9 and later: 223.

---

### Task 1: Session rules

Spec 4.3, the detector's rules. Pure: records and a process list in, working and waiting sessions out.

**Files:**
- Create: `Sources/LidAwakeCore/SessionRules.swift`
- Test: `Tests/LidAwakeCoreTests/SessionRulesTests.swift`

**Interfaces:**
- Consumes: nothing.
- Produces: `SessionRecord(pid:cwd:startedAt:processStartedAt:status:statusUpdatedAt:)`, `ProcessEntry(pid:parent:name:startedAt:)`, `Session(pid:name:)`, `Sessions(working:waiting:disagreeing:)`, `SessionRules.parse(_ data: Data) -> SessionRecord?`, `SessionRules.evaluate(records:processes:now:) -> Sessions`, `SessionRules.maxRecordBytes`.

- [ ] **Step 1: Write the failing tests**

`Tests/LidAwakeCoreTests/SessionRulesTests.swift`:

```swift
import Foundation
import Testing
@testable import LidAwakeCore

private let now = Date(timeIntervalSince1970: 1_798_010_000)
/// 2026-12-23 06:37:07 UTC, the start time in the sample record below.
private let started = Date(timeIntervalSince1970: 1_798_007_827)

/// A record as Claude Code 2.1 writes it, copied from the target Mac.
private let sample = """
{"pid":56737,"sessionId":"ba18e96d","cwd":"/Users/someone/Projects/nothing-threw","startedAt":1798007830002,\
"procStart":"Wed Dec 23 06:37:07 2026","version":"2.1.322","kind":"interactive","entrypoint":"cli",\
"status":"busy","updatedAt":1798007833311,"statusUpdatedAt":1798007833311}
"""

private func record(_ pid: Int32 = 100, status: String? = "busy", cwd: String = "/work/shop",
                    statusUpdatedAt: Date? = nil) -> SessionRecord {
    SessionRecord(pid: pid, cwd: cwd, startedAt: started.addingTimeInterval(3), processStartedAt: started,
                  status: status, statusUpdatedAt: statusUpdatedAt)
}

private func process(_ pid: Int32 = 100, parent: Int32 = 1, name: String = "claude",
                     startedAt: Date = started) -> ProcessEntry {
    ProcessEntry(pid: pid, parent: parent, name: name, startedAt: startedAt)
}

// MARK: Reading a record

@Test func aRealRecordIsRead() {
    let parsed = SessionRules.parse(Data(sample.utf8))
    #expect(parsed?.pid == 56737)
    #expect(parsed?.cwd == "/Users/someone/Projects/nothing-threw")
    #expect(parsed?.status == "busy")
    #expect(parsed?.processStartedAt == started)
    #expect(parsed?.startedAt == Date(timeIntervalSince1970: 1_798_007_830.002))
    #expect(parsed?.statusUpdatedAt == Date(timeIntervalSince1970: 1_798_007_833.311))
}

@Test func aRecordWithoutAStatusIsReadWithNoStatus() {
    let parsed = SessionRules.parse(Data(#"{"pid":7,"cwd":"/a","startedAt":1798007830002}"#.utf8))
    #expect(parsed?.pid == 7)
    #expect(parsed?.status == nil)
    #expect(parsed?.processStartedAt == nil)
}

@Test func aSingleDigitDayIsReadThroughItsPadding() {
    // `ps` pads the day number with a second space.
    #expect(SessionRules.parseProcessStart("Thu Dec  3 06:37:07 2026") == Date(timeIntervalSince1970: 1_796_279_827))
}

@Test(arguments: ["", "not json", "[1,2]", #"{"cwd":"/a"}"#, #"{"pid":"12"}"#, #"{"pid":0}"#, #"{"pid":-4}"#,
                  #"{"pid":12,"cwd":"/a""#])
func whatIsNotARecordIsRefused(text: String) {
    #expect(SessionRules.parse(Data(text.utf8)) == nil)
}

@Test func anOversizedFileIsNotParsed() {
    let padding = String(repeating: " ", count: SessionRules.maxRecordBytes)
    #expect(SessionRules.parse(Data((#"{"pid":7}"# + padding).utf8)) == nil)
}

// MARK: Working and waiting

@Test func aBusySessionWithALiveProcessIsWorking() {
    let found = SessionRules.evaluate(records: [record()], processes: [process()], now: now)
    #expect(found.working == [Session(pid: 100, name: "shop")])
    #expect(found.waiting.isEmpty)
}

@Test func aWaitingSessionIsWaitingAndNotWorking() {
    let found = SessionRules.evaluate(records: [record(status: "waiting")], processes: [process()], now: now)
    #expect(found.working.isEmpty)
    #expect(found.waiting == [Session(pid: 100, name: "shop")])
}

@Test(arguments: ["idle", "BUSY", "thinking", ""])
func idleAndUnknownStatusesAreNotWorking(status: String) {
    let found = SessionRules.evaluate(records: [record(status: status)], processes: [process()], now: now)
    #expect(found == Sessions())
}

@Test func aSessionWhoseProcessIsGoneIsIgnored() {
    let found = SessionRules.evaluate(records: [record()], processes: [process(200)], now: now)
    #expect(found == Sessions())
}

@Test func aProcessThatReusedTheNumberIsNotTheSession() {
    let later = process(startedAt: started.addingTimeInterval(3600))
    #expect(SessionRules.evaluate(records: [record()], processes: [later], now: now) == Sessions())
}

@Test func aStartTimeOffByOneSecondIsTheSameProcess() {
    let rounded = process(startedAt: started.addingTimeInterval(0.9))
    #expect(SessionRules.evaluate(records: [record()], processes: [rounded], now: now).working.count == 1)
}

@Test func withoutAReadableProcessStartTheSessionStartDecides() {
    var unreadable = record()
    unreadable.processStartedAt = nil
    // Started before the session did: the same process.
    #expect(SessionRules.evaluate(records: [unreadable], processes: [process()], now: now).working.count == 1)
    // Started after the session did: a different process that took the number.
    let later = process(startedAt: started.addingTimeInterval(60))
    #expect(SessionRules.evaluate(records: [unreadable], processes: [later], now: now) == Sessions())
    // Nothing to compare against: ignored.
    unreadable.startedAt = nil
    #expect(SessionRules.evaluate(records: [unreadable], processes: [process()], now: now) == Sessions())
}

@Test func anOlderRecordWithoutStatusWorksWhileItHasACaffeinateChild() {
    let old = record(status: nil)
    let caffeinate = process(300, parent: 100, name: "caffeinate")
    #expect(SessionRules.evaluate(records: [old], processes: [process(), caffeinate], now: now).working.count == 1)
    #expect(SessionRules.evaluate(records: [old], processes: [process()], now: now) == Sessions())
    // Somebody else's caffeinate does not count.
    let other = process(300, parent: 999, name: "caffeinate")
    #expect(SessionRules.evaluate(records: [old], processes: [process(), other], now: now) == Sessions())
}

@Test func severalSessionsAreCountedInAStableOrder() {
    let records = [record(300, cwd: "/c"), record(100, cwd: "/a"), record(200, status: "waiting", cwd: "/b")]
    let processes = [process(100), process(200), process(300)]
    let found = SessionRules.evaluate(records: records, processes: processes, now: now)
    #expect(found.working == [Session(pid: 100, name: "a"), Session(pid: 300, name: "c")])
    #expect(found.waiting == [Session(pid: 200, name: "b")])
}

// MARK: The disagreement log

@Test func busyForTenMinutesWithoutCaffeinateIsADisagreementButStillWorking() {
    let long = record(statusUpdatedAt: now.addingTimeInterval(-601))
    let found = SessionRules.evaluate(records: [long], processes: [process()], now: now)
    #expect(found.working.count == 1)
    #expect(found.disagreeing == [Session(pid: 100, name: "shop")])
}

@Test func busyForTenMinutesWithCaffeinateIsNoDisagreement() {
    let long = record(statusUpdatedAt: now.addingTimeInterval(-601))
    let caffeinate = process(300, parent: 100, name: "caffeinate")
    let found = SessionRules.evaluate(records: [long], processes: [process(), caffeinate], now: now)
    #expect(found.disagreeing.isEmpty)
}

@Test func busyForAShortTimeIsNoDisagreement() {
    let short = record(statusUpdatedAt: now.addingTimeInterval(-599))
    #expect(SessionRules.evaluate(records: [short], processes: [process()], now: now).disagreeing.isEmpty)
}

// MARK: Names

@Test(arguments: [("/Users/someone/Projects/nothing-threw", "nothing-threw"), ("/Users/someone/", "someone"),
                  ("/", "a session"), ("", "a session"), ("?", "a session")])
func theNameIsTheLastPartOfTheFolder(cwd: String, expected: String) {
    #expect(SessionRules.name(of: cwd) == expected)
}

@Test func aVeryLongFolderNameIsCut() {
    #expect(SessionRules.name(of: "/x/" + String(repeating: "n", count: 90)).count == 40)
}
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `make test 2>&1 | grep -m 3 error:`
Expected: `error: cannot find 'SessionRules' in scope` (and the same for `SessionRecord`).

- [ ] **Step 3: Write the implementation**

`Sources/LidAwakeCore/SessionRules.swift`:

```swift
import Foundation

/// One record from `~/.claude/sessions/<pid>.json`, reduced to what the rules need. Spec 4.3.
public struct SessionRecord: Equatable, Sendable {
    public var pid: Int32
    public var cwd: String
    /// When Claude Code says the session started.
    public var startedAt: Date?
    /// When the process started, as Claude Code read it from `ps`.
    public var processStartedAt: Date?
    /// Nil when the record has no `status` field (an older Claude Code).
    public var status: String?
    public var statusUpdatedAt: Date?

    public init(pid: Int32, cwd: String, startedAt: Date? = nil, processStartedAt: Date? = nil,
                status: String? = nil, statusUpdatedAt: Date? = nil) {
        self.pid = pid
        self.cwd = cwd
        self.startedAt = startedAt
        self.processStartedAt = processStartedAt
        self.status = status
        self.statusUpdatedAt = statusUpdatedAt
    }
}

/// One running process, as far as the rules care.
public struct ProcessEntry: Equatable, Sendable {
    public var pid: Int32
    public var parent: Int32
    public var name: String
    public var startedAt: Date

    public init(pid: Int32, parent: Int32, name: String, startedAt: Date) {
        self.pid = pid
        self.parent = parent
        self.name = name
        self.startedAt = startedAt
    }
}

public struct Session: Equatable, Sendable {
    public var pid: Int32
    /// The last part of the session's folder, e.g. `nothing-threw`.
    public var name: String

    public init(pid: Int32, name: String) {
        self.pid = pid
        self.name = name
    }
}

/// What the detector found on one scan.
public struct Sessions: Equatable, Sendable {
    public var working: [Session]
    public var waiting: [Session]
    /// Sessions that have said `busy` for a long time without a `caffeinate` child.
    public var disagreeing: [Session]

    public init(working: [Session] = [], waiting: [Session] = [], disagreeing: [Session] = []) {
        self.working = working
        self.waiting = waiting
        self.disagreeing = disagreeing
    }
}

/// Which Claude Code sessions are working and which are waiting. Spec 4.3.
///
/// The session records are Claude Code's own bookkeeping and can change in
/// any release, so everything that depends on their shape is in this file.
public enum SessionRules {
    /// A start time this far from the recorded one still counts as the same process.
    public static let startSkew: TimeInterval = 2
    /// `busy` for longer than this without a `caffeinate` child is worth a log line.
    public static let disagreementAfter: TimeInterval = 600
    /// No record is anywhere near this big. A larger file is not parsed.
    public static let maxRecordBytes = 65_536

    /// Nil when the data is not a session record.
    public static func parse(_ data: Data) -> SessionRecord? {
        guard data.count <= maxRecordBytes,
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let pid = object["pid"] as? Int, pid > 0, pid <= Int(Int32.max) else { return nil }
        func date(_ key: String) -> Date? {
            (object[key] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
        }
        return SessionRecord(pid: Int32(pid),
                             cwd: object["cwd"] as? String ?? "",
                             startedAt: date("startedAt"),
                             processStartedAt: (object["procStart"] as? String).flatMap(parseProcessStart),
                             status: object["status"] as? String,
                             statusUpdatedAt: date("statusUpdatedAt"))
    }

    /// Claude Code records the start as `ps -o lstart=` prints it in the C
    /// locale and UTC: `Wed Dec 23 06:37:07 2026`, with a padded day number.
    static func parseProcessStart(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "EEE MMM d HH:mm:ss yyyy"
        return formatter.date(from: text.split(separator: " ").joined(separator: " "))
    }

    public static func evaluate(records: [SessionRecord], processes: [ProcessEntry], now: Date) -> Sessions {
        var byPid: [Int32: ProcessEntry] = [:]
        var caffeinated = Set<Int32>()
        for process in processes {
            byPid[process.pid] = process
            if process.name == "caffeinate" { caffeinated.insert(process.parent) }
        }

        var result = Sessions()
        for record in records.sorted(by: { $0.pid < $1.pid }) {
            guard let process = byPid[record.pid], isSameProcess(record, process) else { continue }
            let session = Session(pid: record.pid, name: name(of: record.cwd))
            switch record.status {
            case "busy"?:
                result.working.append(session)
                if !caffeinated.contains(record.pid), let since = record.statusUpdatedAt,
                   now.timeIntervalSince(since) > disagreementAfter {
                    result.disagreeing.append(session)
                }
            case "waiting"?:
                result.waiting.append(session)
            case nil:
                // An older Claude Code writes no status. It keeps a `caffeinate` child while it works.
                if caffeinated.contains(record.pid) { result.working.append(session) }
            default:
                // `idle`, and any value this build does not know, is not working.
                break
            }
        }
        return result
    }

    /// A process id is reused after its owner exits, so a live process with
    /// the record's number is only the session if it started when the record says.
    static func isSameProcess(_ record: SessionRecord, _ process: ProcessEntry) -> Bool {
        if let recorded = record.processStartedAt {
            return abs(process.startedAt.timeIntervalSince(recorded)) <= startSkew
        }
        // Without a readable process start: a process that took over the number
        // of a dead session can only have started after that session did.
        if let started = record.startedAt {
            return process.startedAt <= started.addingTimeInterval(startSkew)
        }
        return false
    }

    static func name(of cwd: String) -> String {
        let last = cwd.split(separator: "/").last.map(String.init) ?? ""
        return last.isEmpty || last == "?" ? "a session" : String(last.prefix(40))
    }
}
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `make test 2>&1 | tail -n 1`
Expected: `✔ Test run with 117 tests in 0 suites passed`

- [ ] **Step 5: Commit and push**

```bash
git add Sources/LidAwakeCore/SessionRules.swift Tests/LidAwakeCoreTests/SessionRulesTests.swift
git commit -m "Add session rules" -m "Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push origin main
```

---

### Task 2: Wording

Spec 5.2 and 5.4. Every text the owner reads is built here, from a run record and the app's notes.

**Files:**
- Create: `Sources/LidAwakeCore/Wording.swift`
- Test: `Tests/LidAwakeCoreTests/WordingTests.swift`

**Interfaces:**
- Consumes: `RunRecord`, `StopReason` (existing, `Model.swift`).
- Produces: `RunNotes(finishedAt:waitingIn:stillWorking:)`, `Summary(endedAt:lines:menuLine:isSafetyStop:)`, `Wording.summary(_:notes:timeZone:) -> Summary`, `Wording.finishedMessage(at:lidShutSince:battery:timeZone:)`, `Wording.waitingMessage(in:)`, `Wording.stopMessage(reason:at:stillWorking:timeZone:)`, `Wording.testMessage`, `Wording.working(_:)`, `Wording.words(for:)`, `Wording.clock(_:timeZone:)`, `Wording.duration(_:)`.

- [ ] **Step 1: Write the failing tests**

`Tests/LidAwakeCoreTests/WordingTests.swift`:

```swift
import Foundation
import Testing
@testable import LidAwakeCore

private let utc = TimeZone(identifier: "UTC")!

/// A time of day on 2026-12-23, UTC.
private func at(_ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
    Date(timeIntervalSince1970: 1_797_984_000 + TimeInterval(hour * 3600 + minute * 60 + second))
}

private func run(_ reason: StopReason, from: Date = at(13, 28), to: Date = at(14, 11),
                 battery: (Int, Int) = (78, 71)) -> RunRecord {
    RunRecord(lidShutAt: from, endedAt: to, reason: reason, batteryAtShut: battery.0, batteryAtEnd: battery.1)
}

// MARK: The summary. Spec 5.2.

@Test func theFinishedSummaryMatchesTheSpec() {
    let summary = Wording.summary(run(.finished), notes: RunNotes(finishedAt: at(14, 10)), timeZone: utc)
    #expect(summary.lines == ["Lid shut 13:28 – 14:11. Awake 43 min.",
                              "Claude finished at 14:10. Battery 78% → 71%."])
    #expect(summary.menuLine == "43 min, Claude finished 14:10")
    #expect(summary.isSafetyStop == false)
    #expect(summary.endedAt == at(14, 11))
}

@Test func theTooWarmSummaryMatchesTheSpec() {
    let summary = Wording.summary(run(.tooWarm, to: at(14, 2)), notes: RunNotes(stillWorking: 1), timeZone: utc)
    #expect(summary.lines == ["Lid shut 13:28 – 14:02. Awake 34 min.",
                              "Stopped: too warm. 1 session was still working."])
    #expect(summary.menuLine == "34 min, stopped: too warm")
    #expect(summary.isSafetyStop)
}

@Test func aFinishedSummaryWithoutNotesStillReads() {
    // The app was restarted during the run and lost its notes.
    let summary = Wording.summary(run(.finished), notes: RunNotes(), timeZone: utc)
    #expect(summary.lines[1] == "Claude finished. Battery 78% → 71%.")
    #expect(summary.menuLine == "43 min, Claude finished")
}

@Test func theWaitingSummaryNamesTheSession() {
    let summary = Wording.summary(run(.waiting), notes: RunNotes(waitingIn: "nothing-threw"), timeZone: utc)
    #expect(summary.lines[1] == "Claude is waiting for your answer in nothing-threw. Battery 78% → 71%.")
    #expect(summary.menuLine == "43 min, waiting for your answer")
}

@Test(arguments: [(StopReason.batteryLow, "Stopped: battery low. 2 sessions were still working."),
                  (.timeLimit, "Stopped: time limit. 2 sessions were still working."),
                  (.toolProblem, "Stopped: tool problem. The app stopped answering the guard.")])
func everySafetyStopSaysWhy(reason: StopReason, expected: String) {
    let summary = Wording.summary(run(reason), notes: RunNotes(stillWorking: 2), timeZone: utc)
    #expect(summary.lines[1] == expected)
    #expect(summary.isSafetyStop)
}

@Test func aSafetyStopWithNothingWorkingSaysOnlyWhy() {
    #expect(Wording.summary(run(.timeLimit), notes: RunNotes(stillWorking: 0), timeZone: utc).lines[1]
            == "Stopped: time limit.")
    #expect(Wording.summary(run(.timeLimit), notes: RunNotes(), timeZone: utc).lines[1] == "Stopped: time limit.")
}

@Test func openingTheLidEarlySaysWhatWasStillWorking() {
    let busy = Wording.summary(run(.lidOpened), notes: RunNotes(stillWorking: 2), timeZone: utc)
    #expect(busy.lines[1] == "You opened the lid. 2 sessions were still working. Battery 78% → 71%.")
    #expect(busy.menuLine == "43 min, lid opened")
    #expect(busy.isSafetyStop == false)
    let quiet = Wording.summary(run(.lidOpened), notes: RunNotes(stillWorking: 0), timeZone: utc)
    #expect(quiet.lines[1] == "You opened the lid before the Mac slept. Battery 78% → 71%.")
}

@Test func switchingOffIsSaidPlainly() {
    #expect(Wording.summary(run(.off), notes: RunNotes(), timeZone: utc).lines[1]
            == "lid-awake was switched off. Battery 78% → 71%.")
}

@Test func timesAreShownInTheGivenTimeZone() {
    let bucharest = TimeZone(identifier: "Europe/Bucharest")!
    #expect(Wording.clock(at(13, 28), timeZone: bucharest) == "15:28")
    #expect(Wording.clock(at(23, 59, 59), timeZone: utc) == "23:59")
}

@Test(arguments: [(0.0, "0 s"), (20.4, "20 s"), (59.4, "59 s"), (60.0, "1 min"), (2_580.0, "43 min"),
                  (3_600.0, "1 h"), (4_320.0, "1 h 12 min"), (7_200.0, "2 h"), (-5.0, "0 s")])
func durationsAreShort(seconds: Double, expected: String) {
    #expect(Wording.duration(seconds) == expected)
}

// MARK: The messages. Spec 5.4.

@Test func theFinishedMessageMatchesTheSpec() {
    #expect(Wording.finishedMessage(at: at(14, 10), lidShutSince: at(13, 27), battery: 71, timeZone: utc)
            == "lid-awake: Claude finished at 14:10 after 43 min. Mac is going to sleep. Battery 71%.")
}

@Test func theFinishedMessageWithoutALidTimeLeavesTheDurationOut() {
    #expect(Wording.finishedMessage(at: at(14, 10), lidShutSince: nil, battery: 71, timeZone: utc)
            == "lid-awake: Claude finished at 14:10. Mac is going to sleep. Battery 71%.")
}

@Test func theWaitingMessageMatchesTheSpec() {
    #expect(Wording.waitingMessage(in: "nothing-threw")
            == "lid-awake: Claude is waiting for your answer in nothing-threw. Mac sleeps in 1 min.")
    #expect(Wording.waitingMessage(in: nil) == "lid-awake: Claude is waiting for your answer. Mac sleeps in 1 min.")
}

@Test func theStopMessageMatchesTheSpec() {
    #expect(Wording.stopMessage(reason: .tooWarm, at: at(14, 2), stillWorking: 1, timeZone: utc)
            == "lid-awake: stopped at 14:02, too warm. 1 session was still working.")
    #expect(Wording.stopMessage(reason: .batteryLow, at: at(14, 2), stillWorking: 0, timeZone: utc)
            == "lid-awake: stopped at 14:02, battery low.")
}

@Test func countsReadNaturally() {
    #expect(Wording.working(1) == "1 session working")
    #expect(Wording.working(3) == "3 sessions working")
}
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `make test 2>&1 | grep -m 3 error:`
Expected: `error: cannot find 'Wording' in scope`

- [ ] **Step 3: Write the implementation**

`Sources/LidAwakeCore/Wording.swift`:

```swift
import Foundation

/// What the app noticed during a lid-shut run that the guard cannot know.
public struct RunNotes: Equatable, Sendable {
    /// When the last session stopped working: the start of the grace period.
    public var finishedAt: Date?
    /// The session that was waiting for an answer at that moment.
    public var waitingIn: String?
    /// How many sessions were working when the run was cut short.
    public var stillWorking: Int?

    public init(finishedAt: Date? = nil, waitingIn: String? = nil, stillWorking: Int? = nil) {
        self.finishedAt = finishedAt
        self.waitingIn = waitingIn
        self.stillWorking = stillWorking
    }
}

/// The lid-open summary for one run. Spec 5.2.
public struct Summary: Equatable, Sendable {
    /// When the run ended. This is what tells one run from the next.
    public var endedAt: Date
    /// The two lines of the panel.
    public var lines: [String]
    /// The short form kept in the menu after "Last lid-shut run:".
    public var menuLine: String
    public var isSafetyStop: Bool

    public init(endedAt: Date, lines: [String], menuLine: String, isSafetyStop: Bool) {
        self.endedAt = endedAt
        self.lines = lines
        self.menuLine = menuLine
        self.isSafetyStop = isSafetyStop
    }
}

/// Every text the owner reads. Spec section 5.
public enum Wording {
    public static func clock(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    public static func duration(_ seconds: TimeInterval) -> String {
        let whole = max(0, Int(seconds.rounded()))
        if whole < 60 { return "\(whole) s" }
        let minutes = Int((Double(whole) / 60).rounded())
        if minutes < 60 { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest) min"
    }

    public static func words(for reason: StopReason) -> String {
        switch reason {
        case .finished: return "finished"
        case .waiting: return "waiting for your answer"
        case .off: return "switched off"
        case .tooWarm: return "too warm"
        case .batteryLow: return "battery low"
        case .timeLimit: return "time limit"
        case .toolProblem: return "tool problem"
        case .lidOpened: return "lid opened"
        }
    }

    public static func working(_ count: Int) -> String {
        count == 1 ? "1 session working" : "\(count) sessions working"
    }

    public static func stillWorking(_ count: Int) -> String {
        count == 1 ? "1 session was still working." : "\(count) sessions were still working."
    }

    public static func summary(_ run: RunRecord, notes: RunNotes, timeZone: TimeZone) -> Summary {
        let awake = duration(run.endedAt.timeIntervalSince(run.lidShutAt))
        let first = "Lid shut \(clock(run.lidShutAt, timeZone: timeZone)) – \(clock(run.endedAt, timeZone: timeZone))."
            + " Awake \(awake)."
        let battery = "Battery \(run.batteryAtShut)% → \(run.batteryAtEnd)%."
        let still = notes.stillWorking.flatMap { $0 > 0 ? stillWorking($0) : nil }

        let second: String
        let short: String
        var isSafetyStop = false
        switch run.reason {
        case .finished:
            if let at = notes.finishedAt {
                second = "Claude finished at \(clock(at, timeZone: timeZone)). \(battery)"
                short = "Claude finished \(clock(at, timeZone: timeZone))"
            } else {
                second = "Claude finished. \(battery)"
                short = "Claude finished"
            }
        case .waiting:
            second = "Claude is waiting for your answer\(notes.waitingIn.map { " in \($0)" } ?? ""). \(battery)"
            short = "waiting for your answer"
        case .off:
            second = "lid-awake was switched off. \(battery)"
            short = "switched off"
        case .lidOpened:
            second = (still.map { "You opened the lid. \($0)" } ?? "You opened the lid before the Mac slept.")
                + " \(battery)"
            short = "lid opened"
        case .tooWarm, .batteryLow, .timeLimit:
            isSafetyStop = true
            second = "Stopped: \(words(for: run.reason))." + (still.map { " \($0)" } ?? "")
            short = "stopped: \(words(for: run.reason))"
        case .toolProblem:
            isSafetyStop = true
            second = "Stopped: tool problem. The app stopped answering the guard."
            short = "stopped: tool problem"
        }
        return Summary(endedAt: run.endedAt, lines: [first, second], menuLine: "\(awake), \(short)",
                       isSafetyStop: isSafetyStop)
    }

    // MARK: Messages. Spec 5.4.

    public static func finishedMessage(at: Date, lidShutSince: Date?, battery: Int, timeZone: TimeZone) -> String {
        let after = lidShutSince.map { " after \(duration(at.timeIntervalSince($0)))" } ?? ""
        return "lid-awake: Claude finished at \(clock(at, timeZone: timeZone))\(after)."
            + " Mac is going to sleep. Battery \(battery)%."
    }

    public static func waitingMessage(in name: String?) -> String {
        "lid-awake: Claude is waiting for your answer\(name.map { " in \($0)" } ?? ""). Mac sleeps in 1 min."
    }

    public static func stopMessage(reason: StopReason, at: Date, stillWorking count: Int, timeZone: TimeZone) -> String {
        "lid-awake: stopped at \(clock(at, timeZone: timeZone)), \(words(for: reason))."
            + (count > 0 ? " \(stillWorking(count))" : "")
    }

    public static let testMessage = "lid-awake: test message. Stop reports will arrive here."
}
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `make test 2>&1 | tail -n 1`
Expected: `✔ Test run with 132 tests in 0 suites passed`

- [ ] **Step 5: Commit and push**

```bash
git add Sources/LidAwakeCore/Wording.swift Tests/LidAwakeCoreTests/WordingTests.swift
git commit -m "Add summary and message wording" -m "Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push origin main
```

---

### Task 3: App policy

Spec 3.1, 4.3 and section 5 as one pure function: (what the app remembers, what it reads now, the time) to (what it remembers next, what to do). Plus the menu model.

How it decides, in order, on every tick:

1. **The request.** Off: release once if it was asking, then say nothing. A session working: hold, rewritten every 5 s, at once when the count or the display state changes. Work just stopped: start the 60-second grace period, keep holding, and if the lid is shut play the falling tone and send the finished or waiting message. Grace over: release once, as `finished` or `waiting`.
2. **A safety stop.** When the guard's status says `notice`, announce it once: three beeps and the stop message, if the lid is shut.
3. **The tick.** Every 10 s while the guard's status says `holding` and the lid is shut.
4. **The summary.** When the lid is open and the guard's last run is newer than the last one shown.

"Lid shut" always means: a status file no older than 20 s says the lid is closed, and the app sees no external display. Without a believable status the lid counts as open, so nothing is played or sent.

**Files:**
- Create: `Sources/LidAwakeCore/AppPolicy.swift`
- Test: `Tests/LidAwakeCoreTests/AppPolicyTests.swift`

**Interfaces:**
- Consumes: `Sessions`, `Session` (Task 1); `Wording`, `RunNotes`, `Summary` (Task 2); `Status`, `Request`, `Phase`, `StopReason`, `RunRecord` (existing).
- Produces: `Sound` (`.tick`, `.finished`, `.stop`), `AppReadings(modeOn:sessions:externalDisplay:status:soundsOn:messageOn:)`, `AppPhase` (`.off`, `.idle`, `.asking`, `.grace`), `AppState` (fields `phase`, `lastSummaryFor`, `warning`, `notes`, …), `AppEffect` (`.write(Request)`, `.play(Sound)`, `.send(String)`, `.show(Summary)`, `.log(String)`), `Icon` (`.off`, `.idle`, `.holding(Int)`, `.warning`), `MenuModel(icon:headline:)`, `AppPolicy.step(_:_:now:timeZone:) -> (state: AppState, effects: [AppEffect])`, `AppPolicy.menu(_:_:now:) -> MenuModel`, `AppPolicy.fresh(_:now:) -> Status?`.

- [ ] **Step 1: Write the failing tests**

`Tests/LidAwakeCoreTests/AppPolicyTests.swift`:

```swift
import Foundation
import Testing
@testable import LidAwakeCore

private let utc = TimeZone(identifier: "UTC")!
/// 2026-12-23 14:00:00 UTC.
private let t0 = Date(timeIntervalSince1970: 1_798_034_400)

private func sessions(working: Int = 0, waiting: [String] = []) -> Sessions {
    Sessions(working: (0..<working).map { Session(pid: Int32(100 + $0), name: "work\($0)") },
             waiting: waiting.enumerated().map { Session(pid: Int32(200 + $0.offset), name: $0.element) })
}

/// A status as the guard would have written it `age` seconds before `now`.
private func status(_ phase: Phase = .idle, lidClosed: Bool = false, reason: StopReason? = nil,
                    noticeEndsAt: Date? = nil, lastRun: RunRecord? = nil, lidShutSince: Date? = nil,
                    battery: Int = 71, now: Date = t0, age: TimeInterval = 1) -> Status {
    var state = GuardState()
    state.phase = phase
    state.reason = reason
    state.noticeEndsAt = noticeEndsAt
    state.lastRun = lastRun
    state.lidShutSince = lidShutSince
    let readings = Readings(request: .none, lidClosed: lidClosed, externalDisplay: false,
                            onCharger: false, batteryPercent: battery, heatLevel: 0)
    return Status(state: state, readings: readings, now: now.addingTimeInterval(-age))
}

private func readings(working: Int = 0, waiting: [String] = [], modeOn: Bool = true, ext: Bool = false,
                      status: Status? = status(), sounds: Bool = true, message: Bool = true) -> AppReadings {
    AppReadings(modeOn: modeOn, sessions: sessions(working: working, waiting: waiting), externalDisplay: ext,
                status: status, soundsOn: sounds, messageOn: message)
}

/// Runs the policy over a list of (seconds after t0, readings) and returns the last state and every effect.
private func play(_ steps: [(TimeInterval, AppReadings)],
                  from start: AppState = AppState()) -> (state: AppState, effects: [[AppEffect]]) {
    var state = start
    var all: [[AppEffect]] = []
    for (offset, reading) in steps {
        let (next, effects) = AppPolicy.step(state, reading, now: t0.addingTimeInterval(offset), timeZone: utc)
        state = next
        all.append(effects)
    }
    return (state, all)
}

private func requests(_ effects: [AppEffect]) -> [Request] {
    effects.compactMap { if case .write(let request) = $0 { return request } else { return nil } }
}

private func sounds(_ effects: [AppEffect]) -> [Sound] {
    effects.compactMap { if case .play(let sound) = $0 { return sound } else { return nil } }
}

private func messages(_ effects: [AppEffect]) -> [String] {
    effects.compactMap { if case .send(let text) = $0 { return text } else { return nil } }
}

private func summaries(_ effects: [AppEffect]) -> [Summary] {
    effects.compactMap { if case .show(let summary) = $0 { return summary } else { return nil } }
}

private let run = RunRecord(lidShutAt: t0.addingTimeInterval(-2_580), endedAt: t0.addingTimeInterval(-600),
                            reason: .finished, batteryAtShut: 78, batteryAtEnd: 71)

// MARK: The request. Spec 3.1 and 4.3.

@Test func aWorkingSessionAsksTheGuardToHold() {
    let (state, effects) = play([(0, readings(working: 2))])
    #expect(requests(effects[0]) == [.hold(count: 2, externalDisplay: false)])
    #expect(state.phase == .asking)
}

@Test func theHoldIsRewrittenEveryFiveSeconds() {
    let (_, effects) = play((0...10).map { (TimeInterval($0), readings(working: 1)) })
    let written = effects.map { requests($0).count }
    #expect(written == [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1])
}

@Test func aChangedCountOrDisplayIsWrittenAtOnce() {
    let (_, effects) = play([(0, readings(working: 1)), (1, readings(working: 2)), (2, readings(working: 2, ext: true))])
    #expect(requests(effects[1]) == [.hold(count: 2, externalDisplay: false)])
    #expect(requests(effects[2]) == [.hold(count: 2, externalDisplay: true)])
}

@Test func withNothingWorkingNothingIsAsked() {
    let (state, effects) = play([(0, readings()), (5, readings()), (10, readings())])
    #expect(effects.allSatisfy { requests($0).isEmpty })
    #expect(state.phase == .idle)
}

@Test func theRequestOutlivesTheWorkByOneMinuteThenIsReleasedOnce() {
    var steps: [(TimeInterval, AppReadings)] = [(0, readings(working: 1))]
    steps += stride(from: 5, through: 75, by: 5).map { (TimeInterval($0), readings()) }
    let (state, effects) = play(steps)
    let written = effects.flatMap(requests)
    // Held from 0 s to 60 s, the grace period starting at 5 s, then one release at 65 s.
    #expect(written.dropLast() == Array(repeating: .hold(count: 1, externalDisplay: false), count: 13))
    #expect(written.last == .release(reason: .finished, externalDisplay: false))
    #expect(requests(effects[13]) == [.release(reason: .finished, externalDisplay: false)])
    #expect(requests(effects[14]).isEmpty && requests(effects[15]).isEmpty)
    #expect(state.phase == .idle)
}

@Test func workThatResumesInsideTheGracePeriodCancelsTheRelease() {
    let (state, effects) = play([(0, readings(working: 1)), (5, readings()), (30, readings(working: 1)),
                                 (70, readings(working: 1))])
    #expect(effects.flatMap(requests).allSatisfy { $0 == .hold(count: 1, externalDisplay: false) })
    #expect(state.phase == .asking)
    #expect(state.graceEndsAt == nil)
}

@Test func aSessionWaitingForAnAnswerReleasesAsWaiting() {
    let (_, effects) = play([(0, readings(working: 1)), (5, readings(waiting: ["nothing-threw"])),
                             (65, readings(waiting: ["nothing-threw"]))])
    #expect(requests(effects[2]) == [.release(reason: .waiting, externalDisplay: false)])
}

@Test func theDisplayStateTravelsWithTheRelease() {
    let (_, effects) = play([(0, readings(working: 1, ext: true)), (5, readings(ext: true)), (65, readings(ext: true))])
    #expect(requests(effects[2]) == [.release(reason: .finished, externalDisplay: true)])
}

@Test func aGracePeriodThatOutlivedASleepStillEnds() {
    let (state, effects) = play([(0, readings(working: 1)), (5, readings()), (9_000, readings())])
    #expect(requests(effects[2]) == [.release(reason: .finished, externalDisplay: false)])
    #expect(state.phase == .idle)
}

@Test func theCountNeverLeavesWhatTheGuardAccepts() {
    let (_, effects) = play([(0, readings(working: 1_500))])
    #expect(requests(effects[0]) == [.hold(count: 999, externalDisplay: false)])
}

@Test func aClockSetBackDoesNotSilenceTheRequest() {
    let (_, effects) = play([(100, readings(working: 1)), (40, readings(working: 1))])
    #expect(requests(effects[1]).count == 1)
}

// MARK: The mode. Spec 3.4.

@Test func switchingOffWhileAskingReleasesOnceAndThenSaysNothing() {
    let (state, effects) = play([(0, readings(working: 1)), (1, readings(working: 1, modeOn: false)),
                                 (6, readings(working: 1, modeOn: false)), (30, readings(working: 1, modeOn: false))])
    #expect(requests(effects[1]) == [.release(reason: .off, externalDisplay: false)])
    #expect(requests(effects[2]).isEmpty && requests(effects[3]).isEmpty)
    #expect(state.phase == .off)
}

@Test func switchingOffDuringTheGracePeriodReleasesToo() {
    let (_, effects) = play([(0, readings(working: 1)), (5, readings()), (6, readings(modeOn: false))])
    #expect(requests(effects[2]) == [.release(reason: .off, externalDisplay: false)])
}

@Test func offFromTheStartWritesNothing() {
    let (_, effects) = play([(0, readings(working: 3, modeOn: false)), (5, readings(working: 3, modeOn: false))])
    #expect(effects.allSatisfy { requests($0).isEmpty })
}

@Test func switchingBackOnAsksAgain() {
    let (state, effects) = play([(0, readings(working: 1, modeOn: false)), (1, readings(working: 1))])
    #expect(requests(effects[1]) == [.hold(count: 1, externalDisplay: false)])
    #expect(state.phase == .asking)
}

// MARK: Finished and waiting. Spec 5.3 and 5.4.

@Test func finishingWithTheLidShutPlaysTheToneAndSendsTheMessage() {
    let shut = status(.holding, lidClosed: true, lidShutSince: t0.addingTimeInterval(-2_575), now: t0.addingTimeInterval(5))
    let (state, effects) = play([(0, readings(working: 1, status: status(.holding, lidClosed: true))),
                                 (5, readings(status: shut))])
    #expect(sounds(effects[1]) == [.finished])
    #expect(messages(effects[1]) == ["lid-awake: Claude finished at 14:00 after 43 min. Mac is going to sleep. Battery 71%."])
    #expect(state.notes.finishedAt == t0.addingTimeInterval(5))
}

@Test func finishingWithTheLidOpenIsSilent() {
    let (_, effects) = play([(0, readings(working: 1, status: status(.holding))),
                             (5, readings(status: status(.holding, now: t0.addingTimeInterval(5))))])
    #expect(sounds(effects[1]).isEmpty)
    #expect(messages(effects[1]).isEmpty)
}

@Test func aSessionWaitingWithTheLidShutIsNamedInTheMessage() {
    let shut = status(.holding, lidClosed: true, now: t0.addingTimeInterval(5))
    let (state, effects) = play([(0, readings(working: 1, status: status(.holding, lidClosed: true))),
                                 (5, readings(waiting: ["nothing-threw"], status: shut))])
    #expect(sounds(effects[1]) == [.finished])
    #expect(messages(effects[1]) == ["lid-awake: Claude is waiting for your answer in nothing-threw. Mac sleeps in 1 min."])
    #expect(state.notes.waitingIn == "nothing-threw")
}

@Test func untickedSoundsAndMessagesAreNotProduced() {
    let shut = status(.holding, lidClosed: true, now: t0.addingTimeInterval(5))
    let (_, effects) = play([(0, readings(working: 1, status: status(.holding, lidClosed: true), sounds: false, message: false)),
                             (5, readings(status: shut, sounds: false, message: false)),
                             (20, readings(status: status(.holding, lidClosed: true, now: t0.addingTimeInterval(20)),
                                           sounds: false, message: false))])
    #expect(effects.allSatisfy { sounds($0).isEmpty && messages($0).isEmpty })
}

@Test func aLidClosedAtAnExternalDisplayCountsAsOpen() {
    let closed = status(.holding, lidClosed: true, lastRun: run, now: t0.addingTimeInterval(5))
    let (_, effects) = play([(0, readings(working: 1, ext: true, status: status(.holding, lidClosed: true))),
                             (5, readings(ext: true, status: closed))])
    #expect(sounds(effects[0]).isEmpty && sounds(effects[1]).isEmpty)
    #expect(messages(effects[1]).isEmpty)
    // The owner is at the display, so the summary of the earlier run is shown.
    #expect(summaries(effects[0] + effects[1]).count == 1)
}

// MARK: The tick. Spec 5.3.

@Test func theTickPlaysEveryTenSecondsWhileHeldWithTheLidShut() {
    let steps = (0...25).map { second -> (TimeInterval, AppReadings) in
        let now = t0.addingTimeInterval(TimeInterval(second))
        return (TimeInterval(second), readings(working: 1, status: status(.holding, lidClosed: true, now: now)))
    }
    let (_, effects) = play(steps)
    let ticks = effects.enumerated().filter { sounds($0.element) == [.tick] }.map(\.offset)
    #expect(ticks == [0, 10, 20])
}

@Test func thereIsNoTickWithTheLidOpenOrBeforeTheGuardHolds() {
    let (_, effects) = play([(0, readings(working: 1, status: status(.holding))),
                             (10, readings(working: 1, status: status(.idle, lidClosed: true, now: t0.addingTimeInterval(10))))])
    #expect(effects.allSatisfy { sounds($0).isEmpty })
}

@Test func theFallingToneReplacesTheTickOfItsMoment() {
    let (_, effects) = play([(0, readings(working: 1, status: status(.holding))),
                             (1, readings(status: status(.holding, lidClosed: true, now: t0.addingTimeInterval(1))))])
    #expect(sounds(effects[1]) == [.finished])
}

// MARK: Safety stops. Spec 3.2, 5.3 and 5.4.

@Test func aSafetyStopIsAnnouncedOnce() {
    let ends = t0.addingTimeInterval(15)
    func notice(_ second: TimeInterval) -> AppReadings {
        readings(working: 1, status: status(.notice, lidClosed: true, reason: .tooWarm, noticeEndsAt: ends,
                                            now: t0.addingTimeInterval(second)))
    }
    let (state, effects) = play([(0, notice(0)), (1, notice(1)), (6, notice(6))])
    #expect(sounds(effects[0]) == [.stop])
    #expect(messages(effects[0]) == ["lid-awake: stopped at 14:00, too warm. 1 session was still working."])
    #expect(sounds(effects[1]).isEmpty && messages(effects[1]).isEmpty)
    #expect(sounds(effects[2]).isEmpty && messages(effects[2]).isEmpty)
    #expect(state.notes.stillWorking == 1)
}

@Test func aSecondSafetyStopIsAnnouncedAgain() {
    func notice(_ second: TimeInterval, ends: TimeInterval) -> AppReadings {
        readings(working: 1, status: status(.notice, lidClosed: true, reason: .timeLimit,
                                            noticeEndsAt: t0.addingTimeInterval(ends), now: t0.addingTimeInterval(second)))
    }
    let (_, effects) = play([(0, notice(0, ends: 15)), (500, notice(500, ends: 515))])
    #expect(sounds(effects[0]) == [.stop] && sounds(effects[1]) == [.stop])
}

// MARK: The summary. Spec 5.2.

@Test func theSummaryIsShownOnceWhenTheLidIsOpen() {
    let (state, effects) = play([(0, readings(status: status(lastRun: run))),
                                 (1, readings(status: status(lastRun: run, now: t0.addingTimeInterval(1))))])
    #expect(summaries(effects[0]).map(\.menuLine) == ["33 min, Claude finished"])
    #expect(summaries(effects[1]).isEmpty)
    #expect(state.lastSummaryFor == run.endedAt)
    #expect(state.warning == false)
}

@Test func theSummaryWaitsForTheLidToOpen() {
    let (_, effects) = play([(0, readings(status: status(lidClosed: true, lastRun: run))),
                             (1, readings(status: status(lastRun: run, now: t0.addingTimeInterval(1))))])
    #expect(summaries(effects[0]).isEmpty)
    #expect(summaries(effects[1]).count == 1)
}

@Test func aRunAlreadyShownIsNotShownAgain() {
    var start = AppState()
    start.lastSummaryFor = run.endedAt
    let (_, effects) = play([(0, readings(status: status(lastRun: run)))], from: start)
    #expect(summaries(effects[0]).isEmpty)
}

@Test func theSummaryCarriesWhenTheWorkFinished() {
    // Work stops at 5 s with the lid shut, the release goes out at 65 s, the lid opens at 600 s.
    let ended = RunRecord(lidShutAt: t0.addingTimeInterval(-60), endedAt: t0.addingTimeInterval(66),
                          reason: .finished, batteryAtShut: 78, batteryAtEnd: 77)
    func shut(_ second: TimeInterval) -> Status { status(.holding, lidClosed: true, now: t0.addingTimeInterval(second)) }
    let (state, effects) = play([(0, readings(working: 1, status: shut(0))), (5, readings(status: shut(5))),
                                 (65, readings(status: shut(65))),
                                 (600, readings(status: status(lastRun: ended, now: t0.addingTimeInterval(600))))])
    #expect(summaries(effects[3]).first?.lines == ["Lid shut 13:59 – 14:01. Awake 2 min.",
                                                   "Claude finished at 14:00. Battery 78% → 77%."])
    // The notes belong to that run only.
    #expect(state.notes == RunNotes())
}

@Test func aSafetyStopSummaryRaisesTheWarning() {
    let stopped = RunRecord(lidShutAt: t0.addingTimeInterval(-2_040), endedAt: t0, reason: .tooWarm,
                            batteryAtShut: 78, batteryAtEnd: 70)
    var start = AppState()
    start.notes.stillWorking = 1
    let (state, effects) = play([(60, readings(working: 1, status: status(lastRun: stopped, now: t0.addingTimeInterval(60))))],
                                from: start)
    #expect(summaries(effects[0]).first?.lines[1] == "Stopped: too warm. 1 session was still working.")
    #expect(state.warning)
}

@Test func openingTheLidEarlyCountsWhatIsWorkingNow() {
    let opened = RunRecord(lidShutAt: t0.addingTimeInterval(-300), endedAt: t0, reason: .lidOpened,
                           batteryAtShut: 78, batteryAtEnd: 77)
    let (_, effects) = play([(1, readings(working: 2, status: status(.holding, lastRun: opened, now: t0.addingTimeInterval(1))))])
    #expect(summaries(effects[0]).first?.lines[1] == "You opened the lid. 2 sessions were still working. Battery 78% → 77%.")
}

// MARK: A guard that is not there

@Test func withoutAStatusNothingIsPlayedSentOrShownButTheRequestGoesOut() {
    let (_, effects) = play([(0, readings(working: 1, status: nil)), (5, readings(status: nil))])
    #expect(requests(effects[0]).count == 1)
    #expect(effects.allSatisfy { sounds($0).isEmpty && messages($0).isEmpty && summaries($0).isEmpty })
}

@Test func anOldStatusIsNotBelieved() {
    let old = status(.holding, lidClosed: true, lastRun: run, age: 21)
    let (_, effects) = play([(0, readings(working: 1, status: old))])
    #expect(sounds(effects[0]).isEmpty && summaries(effects[0]).isEmpty)
    #expect(AppPolicy.fresh(old, now: t0) == nil)
    #expect(AppPolicy.fresh(status(age: 20), now: t0) != nil)
}

// MARK: The menu. Spec 5.1.

private func menu(_ steps: [(TimeInterval, AppReadings)], from start: AppState = AppState()) -> MenuModel {
    let (state, _) = play(steps, from: start)
    let last = steps[steps.count - 1]
    return AppPolicy.menu(state, last.1, now: t0.addingTimeInterval(last.0))
}

@Test func offIsDim() {
    #expect(menu([(0, readings(working: 2, modeOn: false))]) == MenuModel(icon: .off, headline: "Off"))
}

@Test func onWithNothingWorkingIsPlain() {
    #expect(menu([(0, readings())]) == MenuModel(icon: .idle, headline: "On: nothing is working"))
}

@Test func holdingShowsTheNumberOfWorkingSessions() {
    #expect(menu([(0, readings(working: 2, status: status(.holding)))])
            == MenuModel(icon: .holding(2), headline: "Awake: 2 sessions working"))
}

@Test func askingBeforeTheGuardAnswersDoesNotClaimToHold() {
    #expect(menu([(0, readings(working: 1, status: status(.idle)))])
            == MenuModel(icon: .idle, headline: "1 session working"))
}

@Test func aLowBatteryThatBlocksTheHoldIsSaid() {
    #expect(menu([(0, readings(working: 1, status: status(.idle, reason: .batteryLow)))])
            == MenuModel(icon: .warning, headline: "Battery low: not holding the Mac awake"))
}

@Test func theGracePeriodCountsDown() {
    let model = menu([(0, readings(working: 1, status: status(.holding))),
                      (5, readings(status: status(.holding, now: t0.addingTimeInterval(5)))),
                      (25, readings(status: status(.holding, now: t0.addingTimeInterval(25))))])
    #expect(model == MenuModel(icon: .holding(0), headline: "Claude finished: releasing in 40 s"))
}

@Test func aMissingGuardIsReportedAfterAMoment() {
    let steps = [0.0, 5, 10, 16].map { ($0, readings(working: 1, status: nil)) }
    #expect(menu(Array(steps.prefix(3))) == MenuModel(icon: .idle, headline: "1 session working"))
    #expect(menu(steps) == MenuModel(icon: .warning, headline: "The guard is not running"))
}

@Test func afterAWakeTheGuardIsNotReportedMissingAtOnce() {
    // The status on disk is hours old for the first seconds after a wake.
    let old = status(.idle, lidClosed: true, age: 7_000)
    var steps: [(TimeInterval, AppReadings)] = [(0, readings()), (1, readings())]
    steps.append((7_200, readings(status: old)))
    #expect(menu(steps) == MenuModel(icon: .idle, headline: "On: nothing is working"))
    steps += [7_205.0, 7_210, 7_215, 7_216].map { ($0, readings(status: old)) }
    #expect(menu(steps).headline == "The guard is not running")
}

@Test func aSafetyStopKeepsTheWarningUntilItIsAcknowledged() {
    var start = AppState()
    start.warning = true
    let steps = [(0.0, readings())]
    #expect(menu(steps, from: start) == MenuModel(icon: .warning, headline: "On: nothing is working"))
    start.warning = false
    #expect(menu(steps, from: start).icon == .idle)
}

@Test func aStoppedGuardIsShownAsStopped() {
    #expect(menu([(0, readings(working: 1, status: status(.stopped, lidClosed: true, reason: .timeLimit)))])
            == MenuModel(icon: .warning, headline: "Stopped: time limit"))
}
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `make test 2>&1 | grep -m 3 error:`
Expected: `error: cannot find 'AppPolicy' in scope` (and the same for `AppReadings`, `AppState`).

- [ ] **Step 3: Write the implementation**

`Sources/LidAwakeCore/AppPolicy.swift`:

```swift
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
        next.lastTickAt = now

        let status = fresh(readings.status, now: now)
        // Lid shut in the guard's sense: closed, and no external display in use.
        // Without a believable status the lid counts as open, so nothing is played or sent.
        let lidShut = status.map { $0.lidClosed && !readings.externalDisplay } ?? false
        let working = readings.sessions.working.count
        let waiting = readings.sessions.waiting
        let ext = readings.externalDisplay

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
            next.phase = .asking
            next.count = working
            next.graceEndsAt = nil
            hold()
        } else {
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
                return MenuModel(icon: .holding(working), headline: "Awake: \(Wording.working(working))")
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
            return MenuModel(icon: .idle, headline: "On: nothing is working")
        }
    }
}
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `make test 2>&1 | tail -n 1`
Expected: `✔ Test run with 175 tests in 0 suites passed`

- [ ] **Step 5: Commit and push**

```bash
git add Sources/LidAwakeCore/AppPolicy.swift Tests/LidAwakeCoreTests/AppPolicyTests.swift
git commit -m "Add app policy and menu model" -m "Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push origin main
```

---

### Task 4: App target, arguments, preferences and log

The executable target and the three small pieces everything else in it uses. `AppMain` is a stand-in here; Task 10 replaces it.

**Files:**
- Modify: `Package.swift` (whole file below)
- Create: `Sources/LidAwakeApp/main.swift`, `Sources/LidAwakeApp/AppMain.swift` (stand-in), `Sources/LidAwakeApp/AppArguments.swift`, `Sources/LidAwakeApp/Preferences.swift`, `Sources/LidAwakeApp/AppLog.swift`
- Test: `Tests/LidAwakeAppTests/Support.swift`, `Tests/LidAwakeAppTests/AppArgumentsTests.swift`, `Tests/LidAwakeAppTests/PreferencesTests.swift`

**Interfaces:**
- Consumes: `ProcessEntry` (Task 1), in the test helper only.
- Produces: `AppArguments.parse(_:home:) throws -> AppArguments` with `dryRun`, `runDirectory`, `sessionsDirectory`, `requestPath`, `statusPath`; `AppArgumentError`; `Preferences(suite:)` with `modeOn`, `soundsOn`, `messageOn`, `recipient`, `lastSummaryFor`, `lastRunLine`, `Preferences.installedSuite`, `Preferences.isUsable(recipient:)`; `AppLog(path:maxBytes:)` with `write(_:now:)`. Test helpers: `makeTemporaryDirectory()`, `write(_:to:)`, `contents(of:)`, `TemporaryPreferences`, `testStart`, `sessionRecord(pid:status:cwd:)`, `sessionProcess(pid:)`.

- [ ] **Step 1: Add the targets**

`Package.swift`, whole file:

```swift
// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "lid-awake",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "lid-awake-guard", targets: ["LidAwakeGuard"]),
        .executable(name: "lid-awake", targets: ["LidAwakeApp"]),
    ],
    targets: [
        .target(name: "LidAwakeCore"),
        .executableTarget(name: "LidAwakeGuard", dependencies: ["LidAwakeCore"]),
        .executableTarget(name: "LidAwakeApp", dependencies: ["LidAwakeCore"]),
        .testTarget(name: "LidAwakeCoreTests", dependencies: ["LidAwakeCore"]),
        .testTarget(name: "LidAwakeGuardTests", dependencies: ["LidAwakeGuard", "LidAwakeCore"]),
        .testTarget(name: "LidAwakeAppTests", dependencies: ["LidAwakeApp", "LidAwakeGuard", "LidAwakeCore"]),
    ],
    swiftLanguageModes: [.v5]
)
```

- [ ] **Step 2: Write the failing tests and their helper**

`Tests/LidAwakeAppTests/Support.swift`:

```swift
import Foundation
import LidAwakeCore
@testable import LidAwakeApp

/// A fresh folder under the system temporary directory. The caller removes it.
func makeTemporaryDirectory() -> String {
    let path = NSTemporaryDirectory() + "lid-awake-app-tests-" + UUID().uuidString
    try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    return path
}

func write(_ text: String, to path: String) {
    FileManager.default.createFile(atPath: path, contents: Data(text.utf8))
}

func contents(of path: String) -> String? {
    FileManager.default.contents(atPath: path).map { String(decoding: $0, as: UTF8.self) }
}

/// Preferences in a domain of their own, removed again when the test ends.
final class TemporaryPreferences {
    let suite = "lid-awake-tests-" + UUID().uuidString
    private(set) lazy var preferences = Preferences(suite: suite)

    deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }
}

/// 2026-12-23 14:00:00 UTC.
let testStart = Date(timeIntervalSince1970: 1_798_034_400)

/// A session record as Claude Code writes it, for a process that started one minute before `testStart`.
func sessionRecord(pid: Int32, status: String?, cwd: String = "/work/shop") -> String {
    let started = Int((testStart.timeIntervalSince1970 - 57) * 1000)
    let statusPart = status.map { #","status":"\#($0)""# } ?? ""
    return #"{"pid":\#(pid),"cwd":"\#(cwd)","startedAt":\#(started)\#(statusPart)}"#
}

func sessionProcess(pid: Int32) -> ProcessEntry {
    ProcessEntry(pid: pid, parent: 1, name: "claude", startedAt: testStart.addingTimeInterval(-60))
}
```

`Tests/LidAwakeAppTests/AppArgumentsTests.swift`:

```swift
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
```

`Tests/LidAwakeAppTests/PreferencesTests.swift`:

```swift
import Foundation
import Testing
@testable import LidAwakeApp

@Test func aFreshInstallIsOnWithSoundsAndNoMessages() {
    let temporary = TemporaryPreferences()
    let preferences = temporary.preferences
    #expect(preferences.modeOn)
    #expect(preferences.soundsOn)
    #expect(preferences.messageOn == false)
    #expect(preferences.recipient == "")
    #expect(preferences.lastSummaryFor == nil)
    #expect(preferences.lastRunLine == nil)
}

@Test func choicesSurviveARestart() {
    let temporary = TemporaryPreferences()
    temporary.preferences.modeOn = false
    temporary.preferences.soundsOn = false
    temporary.preferences.messageOn = true
    temporary.preferences.recipient = "  +40 700 000 000\n"
    temporary.preferences.lastSummaryFor = testStart
    temporary.preferences.lastRunLine = "43 min, Claude finished 14:10"

    let again = Preferences(suite: temporary.suite)
    #expect(again.modeOn == false)
    #expect(again.soundsOn == false)
    #expect(again.messageOn)
    #expect(again.recipient == "+40 700 000 000")
    #expect(again.lastSummaryFor == testStart)
    #expect(again.lastRunLine == "43 min, Claude finished 14:10")
}

@Test(arguments: [("+40700000000", true), ("someone@example.com", true), ("", false), ("   ", false),
                  ("-e evil", false), ("a\nb", false), (String(repeating: "9", count: 101), false)])
func onlyAPlainRecipientIsUsable(recipient: String, usable: Bool) {
    #expect(Preferences.isUsable(recipient: recipient) == usable)
}
```

- [ ] **Step 3: Run the tests to see them fail**

Run: `make test 2>&1 | grep -m 3 error:`
Expected: an error that the target `LidAwakeApp` has no source files, or `cannot find 'AppArguments' in scope`.

- [ ] **Step 4: Write the implementation**

`Sources/LidAwakeApp/main.swift`:

```swift
AppMain.run()
```

`Sources/LidAwakeApp/AppMain.swift`, a stand-in until Task 10:

```swift
import Foundation

/// The app's entry point. Until the menu bar exists it only checks its arguments.
enum AppMain {
    static func run() -> Never {
        do {
            let arguments = try AppArguments.parse(Array(CommandLine.arguments.dropFirst()), home: NSHomeDirectory())
            print("lid-awake: nothing is wired up yet. It would meet the guard in \(arguments.runDirectory).")
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("lid-awake: \(error)\n".utf8))
            exit(64)
        }
    }
}
```

`Sources/LidAwakeApp/AppArguments.swift`:

```swift
import Foundation

struct AppArgumentError: Error, Equatable, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// The app's start-up arguments. The installed app is started with none.
struct AppArguments: Equatable {
    static let installedRunDirectory = "/var/run/lid-awake"

    /// A dry run meets a dry-run guard in its temporary folder, keeps its own
    /// preferences and log, and prints messages instead of sending them.
    var dryRun = false
    var runDirectory = AppArguments.installedRunDirectory
    var sessionsDirectory: String

    var requestPath: String { runDirectory + "/request/hold" }
    var statusPath: String { runDirectory + "/status.json" }

    static func parse(_ arguments: [String], home: String) throws -> AppArguments {
        var dryRun = false
        var runDirectory: String? = nil
        var sessionsDirectory: String? = nil

        var index = 0
        func value(of flag: String) throws -> String {
            index += 1
            guard index < arguments.count else { throw AppArgumentError("\(flag) needs a value") }
            return arguments[index]
        }
        while index < arguments.count {
            let flag = arguments[index]
            switch flag {
            case "--dry-run": dryRun = true
            case "--run-dir": runDirectory = try value(of: flag)
            case "--sessions-dir": sessionsDirectory = try value(of: flag)
            default: throw AppArgumentError("unknown argument '\(flag)'")
            }
            index += 1
        }

        if dryRun {
            // The same default folder as `lid-awake-guard --dry-run`, so the two meet without arguments.
            return AppArguments(dryRun: true,
                                runDirectory: runDirectory ?? NSTemporaryDirectory() + "lid-awake-dry-run",
                                sessionsDirectory: sessionsDirectory ?? home + "/.claude/sessions")
        }
        // The installed app only ever talks to the installed guard and reads the real sessions.
        guard runDirectory == nil else { throw AppArgumentError("--run-dir is only allowed with --dry-run") }
        guard sessionsDirectory == nil else { throw AppArgumentError("--sessions-dir is only allowed with --dry-run") }
        return AppArguments(sessionsDirectory: home + "/.claude/sessions")
    }
}
```

`Sources/LidAwakeApp/Preferences.swift`:

```swift
import Foundation

/// The owner's choices, and what the app must remember across restarts. Spec 4.4.
final class Preferences {
    static let installedSuite = "com.simonaoancea.lid-awake"

    private let defaults: UserDefaults

    init(suite: String) {
        // Inside the installed app the suite is the app's own domain, which
        // UserDefaults only hands out as `standard`.
        defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.register(defaults: ["modeOn": true, "soundsOn": true, "messageOn": false])
    }

    var modeOn: Bool {
        get { defaults.bool(forKey: "modeOn") }
        set { defaults.set(newValue, forKey: "modeOn") }
    }

    var soundsOn: Bool {
        get { defaults.bool(forKey: "soundsOn") }
        set { defaults.set(newValue, forKey: "soundsOn") }
    }

    /// "Message my phone" is ticked. Nothing is sent without a recipient.
    var messageOn: Bool {
        get { defaults.bool(forKey: "messageOn") }
        set { defaults.set(newValue, forKey: "messageOn") }
    }

    /// A phone number or an Apple ID email, as the owner typed it.
    var recipient: String {
        get { defaults.string(forKey: "recipient") ?? "" }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "recipient") }
    }

    /// The end of the last run whose summary was shown.
    var lastSummaryFor: Date? {
        get { defaults.object(forKey: "lastSummaryFor") as? Date }
        set { defaults.set(newValue, forKey: "lastSummaryFor") }
    }

    /// The menu's "Last lid-shut run" line.
    var lastRunLine: String? {
        get { defaults.string(forKey: "lastRunLine") }
        set { defaults.set(newValue, forKey: "lastRunLine") }
    }

    /// What a recipient must look like before anything is sent to it.
    static func isUsable(recipient: String) -> Bool {
        let trimmed = recipient.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.count <= 100 && !trimmed.hasPrefix("-")
            && !trimmed.contains(where: { $0.isNewline })
    }
}
```

`Sources/LidAwakeApp/AppLog.swift`:

```swift
import Foundation

/// The app's own log, one line per thing worth knowing later. With no path it
/// prints, which is what a dry run uses. It is the guard's log in miniature;
/// the two are separate because the guard must not depend on app code.
final class AppLog {
    private let path: String?
    private let maxBytes: Int
    private let formatter = ISO8601DateFormatter()

    init(path: String?, maxBytes: Int = 1_000_000) {
        self.path = path
        self.maxBytes = maxBytes
    }

    func write(_ message: String, now: Date = Date()) {
        let line = "\(formatter.string(from: now)) \(message)\n"
        guard let path else {
            print(line, terminator: "")
            fflush(stdout)
            return
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
        if size >= maxBytes {
            try? FileManager.default.removeItem(atPath: path + ".1")
            try? FileManager.default.moveItem(atPath: path, toPath: path + ".1")
        }
        if let handle = FileHandle(forWritingAtPath: path) {
            // A log that cannot be written must never stop the app.
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
            try? handle.close()
        } else {
            FileManager.default.createFile(atPath: path, contents: Data(line.utf8),
                                           attributes: [.posixPermissions: 0o644])
        }
    }
}
```

- [ ] **Step 5: Run the tests to see them pass**

Run: `make test 2>&1 | tail -n 1`
Expected: `✔ Test run with 182 tests in 0 suites passed`

Run: `swift run lid-awake --dry-run`
Expected: one line starting `lid-awake: nothing is wired up yet.`

- [ ] **Step 6: Commit and push**

```bash
git add Package.swift Sources/LidAwakeApp Tests/LidAwakeAppTests
git commit -m "Add app target with arguments, preferences and log" -m "Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push origin main
```

---

### Task 5: Request writer

Spec 4.4, and the first item carried over from the review: the guard may read at any moment, so the app never writes the request in place.

**Files:**
- Create: `Sources/LidAwakeApp/RequestWriter.swift`
- Test: `Tests/LidAwakeAppTests/RequestWriterTests.swift`

**Interfaces:**
- Consumes: `Request`, `RequestLine.format` (existing core); `RequestReader.read(path:ownerUID:now:timeout:)` (existing guard, in one test: what the app writes, the guard must read).
- Produces: `RequestWriter(path:)` with `write(_ request: Request) throws`; `RequestWriter.WriteError`.

- [ ] **Step 1: Write the failing tests**

`Tests/LidAwakeAppTests/RequestWriterTests.swift`:

```swift
import Foundation
import Testing
import LidAwakeCore
@testable import LidAwakeApp
@testable import LidAwakeGuard

@Test func theRequestIsOneLine() throws {
    let directory = makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(atPath: directory) }
    let writer = RequestWriter(path: directory + "/hold")
    try writer.write(.hold(count: 2, externalDisplay: true))
    #expect(contents(of: directory + "/hold") == "v1 hold 2 ext\n")
    try writer.write(.release(reason: .finished, externalDisplay: false))
    #expect(contents(of: directory + "/hold") == "v1 release finished\n")
}

@Test func nothingButTheRequestIsLeftInTheFolder() throws {
    let directory = makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(atPath: directory) }
    let writer = RequestWriter(path: directory + "/hold")
    try writer.write(.hold(count: 1, externalDisplay: false))
    try writer.write(.hold(count: 1, externalDisplay: false))
    #expect(try FileManager.default.contentsOfDirectory(atPath: directory) == ["hold"])
}

@Test func theGuardReadsWhatTheAppWrites() throws {
    let directory = makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(atPath: directory) }
    try RequestWriter(path: directory + "/hold").write(.hold(count: 3, externalDisplay: true))
    let read = RequestReader.read(path: directory + "/hold", ownerUID: getuid(), now: Date(), timeout: 30)
    #expect(read == .hold(count: 3, externalDisplay: true))
}

@Test func aRewriteMakesTheRequestFreshAgain() throws {
    let directory = makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(atPath: directory) }
    let path = directory + "/hold"
    let writer = RequestWriter(path: path)
    try writer.write(.hold(count: 1, externalDisplay: false))
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -120)], ofItemAtPath: path)
    #expect(RequestReader.read(path: path, ownerUID: getuid(), now: Date(), timeout: 30) == .none)
    try writer.write(.hold(count: 1, externalDisplay: false))
    #expect(RequestReader.read(path: path, ownerUID: getuid(), now: Date(), timeout: 30)
            == .hold(count: 1, externalDisplay: false))
}

@Test func aMissingFolderIsAnErrorThatSaysWhere() {
    let writer = RequestWriter(path: "/nonexistent-lid-awake/request/hold")
    #expect(throws: RequestWriter.WriteError.self) { try writer.write(.hold(count: 1, externalDisplay: false)) }
    do {
        try writer.write(.hold(count: 1, externalDisplay: false))
    } catch {
        #expect("\(error)".contains("/nonexistent-lid-awake/request/hold.new"))
    }
}

@Test func noRequestMeansNothingIsWritten() throws {
    let directory = makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(atPath: directory) }
    try RequestWriter(path: directory + "/hold").write(.none)
    #expect(try FileManager.default.contentsOfDirectory(atPath: directory).isEmpty)
}
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `make test 2>&1 | grep -m 3 error:`
Expected: `error: cannot find 'RequestWriter' in scope`

- [ ] **Step 3: Write the implementation**

`Sources/LidAwakeApp/RequestWriter.swift`:

```swift
import Foundation
import LidAwakeCore

/// Writes the request the guard reads. Spec 4.4.
///
/// The guard may read at any moment, so the line goes into a second file in
/// the same folder, which is then renamed over the request. A reader sees the
/// old line or the new one, never half of one.
struct RequestWriter {
    struct WriteError: Error, CustomStringConvertible {
        let description: String
    }

    let path: String

    func write(_ request: Request) throws {
        guard let line = RequestLine.format(request) else { return }
        let temporary = path + ".new"
        let descriptor = open(temporary, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC, 0o644)
        guard descriptor >= 0 else {
            throw WriteError(description: "cannot create \(temporary): \(String(cString: strerror(errno)))")
        }
        let bytes = Array((line + "\n").utf8)
        let written = Darwin.write(descriptor, bytes, bytes.count)
        let problem = errno
        close(descriptor)
        guard written == bytes.count else {
            unlink(temporary)
            throw WriteError(description: "cannot write \(temporary): \(String(cString: strerror(problem)))")
        }
        guard rename(temporary, path) == 0 else {
            let problem = errno
            unlink(temporary)
            throw WriteError(description: "cannot replace \(path): \(String(cString: strerror(problem)))")
        }
    }
}
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `make test 2>&1 | tail -n 1`
Expected: `✔ Test run with 188 tests in 0 suites passed`

- [ ] **Step 5: Commit and push**

```bash
git add Sources/LidAwakeApp/RequestWriter.swift Tests/LidAwakeAppTests/RequestWriterTests.swift
git commit -m "Add request writer" -m "Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push origin main
```

---

### Task 6: Process list and session scanner

Spec 4.3, the detector's reading half. It opens only `*.json` in the sessions folder; the key files next to them are never read.

**Files:**
- Create: `Sources/LidAwakeApp/ProcessList.swift`, `Sources/LidAwakeApp/SessionScanner.swift`
- Test: `Tests/LidAwakeAppTests/SessionScannerTests.swift`

**Interfaces:**
- Consumes: `SessionRules.parse`, `SessionRules.evaluate`, `SessionRules.maxRecordBytes`, `SessionRecord`, `ProcessEntry`, `Sessions` (Task 1); `sessionRecord`, `sessionProcess`, `testStart` (Task 4 helpers).
- Produces: `ProcessList.current() -> [ProcessEntry]`; `SessionScanner(directory:processes:)` with `scan(now:) -> Sessions`; `SessionScanner.keepFor`.

- [ ] **Step 1: Write the failing tests**

`Tests/LidAwakeAppTests/SessionScannerTests.swift`:

```swift
import Foundation
import Testing
import LidAwakeCore
@testable import LidAwakeApp

private final class Folder {
    let path = makeTemporaryDirectory()
    private(set) lazy var scanner = SessionScanner(directory: path, processes: {
        [sessionProcess(pid: 100), sessionProcess(pid: 200)]
    })

    deinit { try? FileManager.default.removeItem(atPath: path) }

    func put(_ name: String, _ text: String) { write(text, to: path + "/" + name) }
}

@Test func recordsInTheFolderAreRead() {
    let folder = Folder()
    folder.put("100.json", sessionRecord(pid: 100, status: "busy"))
    folder.put("200.json", sessionRecord(pid: 200, status: "waiting", cwd: "/work/nothing-threw"))
    let found = folder.scanner.scan(now: testStart)
    #expect(found.working == [Session(pid: 100, name: "shop")])
    #expect(found.waiting == [Session(pid: 200, name: "nothing-threw")])
}

@Test func onlyRecordFilesAreOpened() {
    let folder = Folder()
    // Claude Code keeps a key file next to each record. It must never be read as one.
    folder.put("100.abcdef.key", sessionRecord(pid: 100, status: "busy"))
    folder.put("notes.txt", sessionRecord(pid: 200, status: "busy"))
    #expect(folder.scanner.scan(now: testStart) == Sessions())
}

@Test func aMissingFolderMeansNoSessions() {
    let scanner = SessionScanner(directory: "/nonexistent-lid-awake/sessions", processes: { [] })
    #expect(scanner.scan(now: testStart) == Sessions())
}

@Test func aRecordCaughtHalfWrittenKeepsItsLastValue() {
    let folder = Folder()
    folder.put("100.json", sessionRecord(pid: 100, status: "busy"))
    #expect(folder.scanner.scan(now: testStart).working.count == 1)

    folder.put("100.json", #"{"pid":100,"cwd":"/work/sh"#)
    #expect(folder.scanner.scan(now: testStart.addingTimeInterval(5)).working.count == 1)
    #expect(folder.scanner.scan(now: testStart.addingTimeInterval(15)).working.count == 1)
    // It is not kept for ever: a record that stays unreadable is dropped.
    #expect(folder.scanner.scan(now: testStart.addingTimeInterval(20)) == Sessions())
}

@Test func aRecordThatWasNeverReadableIsSkippedAndTheOthersCount() {
    let folder = Folder()
    folder.put("100.json", "not json at all")
    folder.put("200.json", sessionRecord(pid: 200, status: "busy"))
    #expect(folder.scanner.scan(now: testStart).working == [Session(pid: 200, name: "shop")])
}

@Test func aRemovedRecordIsGoneAtOnce() {
    let folder = Folder()
    folder.put("100.json", sessionRecord(pid: 100, status: "busy"))
    #expect(folder.scanner.scan(now: testStart).working.count == 1)
    try? FileManager.default.removeItem(atPath: folder.path + "/100.json")
    #expect(folder.scanner.scan(now: testStart.addingTimeInterval(5)) == Sessions())
}

@Test func whatIsNotAPlainSmallFileIsSkipped() throws {
    let folder = Folder()
    try FileManager.default.createDirectory(atPath: folder.path + "/100.json", withIntermediateDirectories: false)
    folder.put("200.json", sessionRecord(pid: 200, status: "busy")
               + String(repeating: " ", count: SessionRules.maxRecordBytes))
    #expect(folder.scanner.scan(now: testStart) == Sessions())
}

@Test func theRealProcessListContainsThisProcess() {
    let me = ProcessList.current().first { $0.pid == getpid() }
    #expect(me != nil)
    #expect(me?.parent == getppid())
    #expect(me.map { abs($0.startedAt.timeIntervalSinceNow) < 3_600 } == true)
    #expect(me?.name.isEmpty == false)
}
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `make test 2>&1 | grep -m 3 error:`
Expected: `error: cannot find 'SessionScanner' in scope`

- [ ] **Step 3: Write the implementation**

`Sources/LidAwakeApp/ProcessList.swift`:

```swift
import Darwin
import Foundation
import LidAwakeCore

/// The running processes, read from the kernel. A process that cannot be read
/// (another user's, or one that exited meanwhile) is left out.
enum ProcessList {
    static func current() -> [ProcessEntry] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(estimate) + 64)
        let filled = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        guard filled > 0 else { return [] }

        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        var entries: [ProcessEntry] = []
        for pid in pids.prefix(Int(filled)) where pid > 0 {
            var info = proc_bsdinfo()
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { continue }
            let long = text(&info.pbi_name)
            let started = Date(timeIntervalSince1970: TimeInterval(info.pbi_start_tvsec)
                               + TimeInterval(info.pbi_start_tvusec) / 1_000_000)
            entries.append(ProcessEntry(pid: pid, parent: Int32(bitPattern: info.pbi_ppid),
                                        name: long.isEmpty ? text(&info.pbi_comm) : long, startedAt: started))
        }
        return entries
    }

    /// A fixed-size C character field as a string.
    private static func text<Field>(_ field: inout Field) -> String {
        withUnsafeBytes(of: &field) { bytes in
            String(decoding: bytes.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
    }
}
```

`Sources/LidAwakeApp/SessionScanner.swift`:

```swift
import Foundation
import LidAwakeCore

/// Reads Claude Code's session records and the process list, and applies the
/// session rules. Spec 4.3.
final class SessionScanner {
    /// A record that cannot be read for a moment keeps its last value this long.
    static let keepFor: TimeInterval = 15

    private let directory: String
    private let processes: () -> [ProcessEntry]
    private var lastGood: [String: (record: SessionRecord, at: Date)] = [:]

    init(directory: String, processes: @escaping () -> [ProcessEntry] = ProcessList.current) {
        self.directory = directory
        self.processes = processes
    }

    func scan(now: Date = Date()) -> Sessions {
        // The folder also holds each session's key file. Only the records are opened.
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? [])
            .filter { $0.hasSuffix(".json") }
        var records: [SessionRecord] = []
        var kept: [String: (record: SessionRecord, at: Date)] = [:]
        for name in names {
            if let record = read(directory + "/" + name) {
                records.append(record)
                kept[name] = (record, now)
            } else if let last = lastGood[name], (0...Self.keepFor).contains(now.timeIntervalSince(last.at)) {
                // Caught half-written. One unreadable moment must not look like
                // the end of the work, or the finished sound and message go out early.
                records.append(last.record)
                kept[name] = last
            }
        }
        lastGood = kept
        return SessionRules.evaluate(records: records, processes: processes(), now: now)
    }

    private func read(_ path: String) -> SessionRecord? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? Int, size <= SessionRules.maxRecordBytes,
              let data = FileManager.default.contents(atPath: path) else { return nil }
        return SessionRules.parse(data)
    }
}
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `make test 2>&1 | tail -n 1`
Expected: `✔ Test run with 196 tests in 0 suites passed`

- [ ] **Step 5: Commit and push**

```bash
git add Sources/LidAwakeApp/ProcessList.swift Sources/LidAwakeApp/SessionScanner.swift Tests/LidAwakeAppTests/SessionScannerTests.swift
git commit -m "Add process list and session scanner" -m "Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push origin main
```

---

### Task 7: Sounds

Spec 5.3. Three sounds as samples, generated in code, played as an in-memory WAV through the current output device at the current volume.

**Files:**
- Create: `Sources/LidAwakeApp/Tones.swift`
- Test: `Tests/LidAwakeAppTests/TonesTests.swift`

**Interfaces:**
- Consumes: `Sound` (Task 3).
- Produces: `Tones.samples(for:) -> [Float]`, `Tones.wav(_:) -> Data`, `Tones.sampleRate`; `protocol SoundPlaying { func play(_ sound: Sound) }`; `SystemSounds: SoundPlaying`.

- [ ] **Step 1: Write the failing tests**

`Tests/LidAwakeAppTests/TonesTests.swift`:

```swift
import Foundation
import Testing
import LidAwakeCore
@testable import LidAwakeApp

/// How often the samples cross zero, per second.
private func crossings(_ samples: ArraySlice<Float>) -> Double {
    var count = 0
    var previous: Float = 0
    for sample in samples where sample != 0 {
        if previous != 0 && (sample > 0) != (previous > 0) { count += 1 }
        previous = sample
    }
    return Double(count) / (Double(samples.count) / Tones.sampleRate)
}

@Test(arguments: Sound.allCases)
func everySoundIsShortAndNeverClips(sound: Sound) {
    let samples = Tones.samples(for: sound)
    #expect(!samples.isEmpty)
    #expect(Double(samples.count) / Tones.sampleRate <= 1.0)
    #expect(samples.allSatisfy { abs($0) <= 1 })
    // No click: it starts and ends in silence.
    #expect(abs(samples.first ?? 1) < 0.01 && abs(samples.last ?? 1) < 0.01)
}

@Test func theTickIsTheQuietestAndTheStopTheLoudest() {
    func peak(_ sound: Sound) -> Float { Tones.samples(for: sound).map(abs).max() ?? 0 }
    #expect(peak(.tick) < peak(.finished))
    #expect(peak(.finished) < peak(.stop))
    #expect(peak(.tick) > 0.02)
}

@Test func theFinishedToneFalls() {
    let samples = Tones.samples(for: .finished)
    let quarter = samples.count / 4
    #expect(crossings(samples[..<quarter]) > crossings(samples[(samples.count - quarter)...]) * 1.2)
}

@Test func theStopSoundIsThreeBeeps() {
    let samples = Tones.samples(for: .stop)
    // Count the stretches of sound separated by at least 50 ms of silence.
    let quiet = Int(0.05 * Tones.sampleRate)
    var beeps = 0
    var silence = quiet
    for sample in samples {
        if abs(sample) > 0.01 {
            if silence >= quiet { beeps += 1 }
            silence = 0
        } else {
            silence += 1
        }
    }
    #expect(beeps == 3)
}

@Test func theWavHeaderDescribesTheSamples() {
    let samples: [Float] = [0, 0.5, -0.5, 1, -1, 2]
    let data = Tones.wav(samples)
    #expect(data.count == 44 + samples.count * 2)
    #expect(String(decoding: data[0..<4], as: UTF8.self) == "RIFF")
    #expect(String(decoding: data[8..<16], as: UTF8.self) == "WAVEfmt ")
    #expect(String(decoding: data[36..<40], as: UTF8.self) == "data")
    func number(_ range: Range<Int>) -> Int {
        data[range].reversed().reduce(0) { $0 << 8 | Int($1) }
    }
    #expect(number(4..<8) == 36 + samples.count * 2)
    #expect(number(22..<24) == 1)
    #expect(number(24..<28) == 44_100)
    #expect(number(34..<36) == 16)
    #expect(number(40..<44) == samples.count * 2)
    // Full scale, and a value beyond it is held at full scale rather than wrapping round.
    #expect(number(50..<52) == Int(Int16.max))
    #expect(number(54..<56) == Int(Int16.max))
}
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `make test 2>&1 | grep -m 3 error:`
Expected: `error: cannot find 'Tones' in scope`

- [ ] **Step 3: Write the implementation**

`Sources/LidAwakeApp/Tones.swift`:

```swift
import AppKit
import LidAwakeCore

/// The three sounds as samples, generated in code: the project ships no audio
/// files. Spec 5.3.
enum Tones {
    static let sampleRate = 44_100.0

    static func samples(for sound: Sound) -> [Float] {
        switch sound {
        case .tick:
            // Soft: quiet, short, and fading from its first moment.
            return tone(from: 1_000, to: 1_000, seconds: 0.04, amplitude: 0.2, decay: 90)
        case .finished:
            return tone(from: 880, to: 523, seconds: 0.4, amplitude: 0.35)
        case .stop:
            // Sharper: higher, louder, with an overtone, three times.
            let beep = tone(from: 1_568, to: 1_568, seconds: 0.11, amplitude: 0.5, overtone: 0.3)
            let gap = [Float](repeating: 0, count: Int(0.09 * sampleRate))
            return beep + gap + beep + gap + beep
        }
    }

    /// A sine that glides from one pitch to another, with short ramps at both
    /// ends so that it starts and stops without a click.
    static func tone(from start: Double, to end: Double, seconds: Double, amplitude: Double,
                     decay: Double = 0, overtone: Double = 0) -> [Float] {
        let count = Int(seconds * sampleRate)
        let ramp = min(Int(0.005 * sampleRate), count / 2)
        var phase = 0.0
        var samples = [Float](repeating: 0, count: count)
        for index in 0..<count {
            let progress = Double(index) / Double(max(count - 1, 1))
            phase += 2 * Double.pi * (start + (end - start) * progress) / sampleRate
            var value = sin(phase) + overtone * sin(3 * phase)
            value *= amplitude / (1 + overtone)
            value *= exp(-decay * Double(index) / sampleRate)
            value *= min(1, Double(index) / Double(max(ramp, 1)), Double(count - 1 - index) / Double(max(ramp, 1)))
            samples[index] = Float(value)
        }
        return samples
    }

    /// The samples as a 16-bit mono WAV file in memory.
    static func wav(_ samples: [Float]) -> Data {
        var data = Data()
        func append<Value: FixedWidthInteger>(_ value: Value) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        let dataBytes = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8))
        append(36 + dataBytes)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16))                    // size of the format block
        append(UInt16(1))                     // plain PCM
        append(UInt16(1))                     // one channel
        append(UInt32(sampleRate))
        append(UInt32(sampleRate) * 2)        // bytes per second
        append(UInt16(2))                     // bytes per sample
        append(UInt16(16))                    // bits per sample
        data.append(contentsOf: Array("data".utf8))
        append(dataBytes)
        for sample in samples {
            append(Int16(max(-1, min(1, sample)) * Float(Int16.max)))
        }
        return data
    }
}

protocol SoundPlaying: AnyObject {
    func play(_ sound: Sound)
}

/// Plays through the current output device at the current volume, and changes
/// neither. A muted Mac stays silent.
final class SystemSounds: SoundPlaying {
    private var players: [Sound: NSSound] = [:]

    init() {
        for sound in Sound.allCases {
            players[sound] = NSSound(data: Tones.wav(Tones.samples(for: sound)))
        }
    }

    func play(_ sound: Sound) {
        guard let player = players[sound] else { return }
        player.stop()
        player.play()
    }
}
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `make test 2>&1 | tail -n 1`
Expected: `✔ Test run with 201 tests in 0 suites passed`

- [ ] **Step 5: Commit and push**

```bash
git add Sources/LidAwakeApp/Tones.swift Tests/LidAwakeAppTests/TonesTests.swift
git commit -m "Add generated sounds" -m "Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push origin main
```

---

### Task 8: Messenger

Spec 5.4. The text and the recipient are arguments of a fixed script, never part of it. The hand-off runs off the main thread, one at a time, and is given up after 20 s.

**Files:**
- Create: `Sources/LidAwakeApp/Messenger.swift`
- Test: `Tests/LidAwakeAppTests/MessengerTests.swift`

**Interfaces:**
- Consumes: `AppLog` (Task 4).
- Produces: `MessageOutcome` (`.handedOver`, `.failed(String)`, `.timedOut`); `protocol MessageSending { func send(_ text: String, to recipient: String, completion: @escaping (MessageOutcome) -> Void) }`; `AppleScriptMessenger(executable:timeout:arguments:)`, `AppleScriptMessenger.arguments(text:recipient:)`, `AppleScriptMessenger.script`; `PrintingMessenger(log:)`. Completions arrive on the main queue.

- [ ] **Step 1: Write the failing tests**

`Tests/LidAwakeAppTests/MessengerTests.swift`:

```swift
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
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `make test 2>&1 | grep -m 3 error:`
Expected: `error: cannot find 'AppleScriptMessenger' in scope`

- [ ] **Step 3: Write the implementation**

`Sources/LidAwakeApp/Messenger.swift`:

```swift
import Foundation

enum MessageOutcome: Equatable {
    /// Messages accepted the text. Delivery cannot be confirmed from here.
    case handedOver
    case failed(String)
    case timedOut
}

protocol MessageSending: AnyObject {
    func send(_ text: String, to recipient: String, completion: @escaping (MessageOutcome) -> Void)
}

/// Hands a text to the Messages app with AppleScript. Spec 5.4.
///
/// The text and the recipient travel as arguments of the script, never as
/// part of its source, so nothing in a folder name can change what it does.
final class AppleScriptMessenger: MessageSending {
    static let script = [
        "on run {theRecipient, theText}",
        "tell application \"Messages\"",
        "set theService to 1st account whose service type = iMessage",
        "send theText to participant theRecipient of theService",
        "end tell",
        "end run",
    ]

    static func arguments(text: String, recipient: String) -> [String] {
        script.flatMap { ["-e", $0] } + [recipient, text]
    }

    private let executable: String
    private let timeout: TimeInterval
    private let arguments: (String, String) -> [String]
    /// One at a time: a hand-off that hangs holds up the next one, it does not pile up beside it.
    private let queue = DispatchQueue(label: "com.simonaoancea.lid-awake.messages")

    init(executable: String = "/usr/bin/osascript", timeout: TimeInterval = 20,
         arguments: @escaping (String, String) -> [String] = AppleScriptMessenger.arguments) {
        self.executable = executable
        self.timeout = timeout
        self.arguments = arguments
    }

    func send(_ text: String, to recipient: String, completion: @escaping (MessageOutcome) -> Void) {
        queue.async {
            let outcome = self.run(self.arguments(text, recipient))
            DispatchQueue.main.async { completion(outcome) }
        }
    }

    private func run(_ arguments: [String]) -> MessageOutcome {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let errors = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errors
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do {
            try process.run()
        } catch {
            return .failed(error.localizedDescription)
        }
        if finished.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            if finished.wait(timeout: .now() + 2) == .timedOut { kill(process.processIdentifier, SIGKILL) }
            return .timedOut
        }
        if process.terminationStatus == 0 { return .handedOver }
        let said = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return .failed(said.isEmpty ? "osascript ended with status \(process.terminationStatus)" : String(said.prefix(300)))
    }
}

/// A dry run says what it would send.
final class PrintingMessenger: MessageSending {
    private let log: AppLog

    init(log: AppLog) {
        self.log = log
    }

    func send(_ text: String, to recipient: String, completion: @escaping (MessageOutcome) -> Void) {
        log.write("dry run: would send: \(text)")
        completion(.handedOver)
    }
}
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `make test 2>&1 | tail -n 1`
Expected: `✔ Test run with 207 tests in 0 suites passed`

- [ ] **Step 5: Commit and push**

```bash
git add Sources/LidAwakeApp/Messenger.swift Tests/LidAwakeAppTests/MessengerTests.swift
git commit -m "Add messenger with a time limit" -m "Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push origin main
```

---

### Task 9: App loop

Spec 4.3. One tick: scan (every 5 s), read the status file and the display state, call the policy, carry out the effects, keep the menu model.

**Files:**
- Create: `Sources/LidAwakeApp/AppLoop.swift`
- Test: `Tests/LidAwakeAppTests/AppLoopTests.swift`

**Interfaces:**
- Consumes: `AppPolicy.step`, `AppPolicy.menu`, `AppState`, `AppReadings`, `AppEffect`, `MenuModel`, `Summary` (Tasks 2, 3); `SessionScanner` (Task 6); `RequestWriter` (Task 5); `SoundPlaying` (Task 7); `MessageSending`, `MessageOutcome` (Task 8); `Preferences`, `AppLog` (Task 4); `StatusFile.decode` (existing).
- Produces: `AppLoop(configuration:scanner:externalDisplay:preferences:sounds:messenger:log:now:present:)`, `AppLoop.Configuration(requestPath:statusPath:timeZone:)`, `tick(now:)`, `acknowledgeWarning(now:)`, `send(_:completion:)`, `shutdown(now:)`, read-only `state` and `menu`.

- [ ] **Step 1: Write the failing tests**

`Tests/LidAwakeAppTests/AppLoopTests.swift`:

```swift
import Foundation
import Testing
import LidAwakeCore
@testable import LidAwakeApp

private final class RecordingSounds: SoundPlaying {
    var played: [Sound] = []
    func play(_ sound: Sound) { played.append(sound) }
}

private final class RecordingMessenger: MessageSending {
    var sent: [(text: String, recipient: String)] = []
    var outcome = MessageOutcome.handedOver

    func send(_ text: String, to recipient: String, completion: @escaping (MessageOutcome) -> Void) {
        sent.append((text, recipient))
        completion(outcome)
    }
}

/// An app loop wired to fakes, with its files in a temporary folder.
private final class Rig {
    let directory = makeTemporaryDirectory()
    let temporary = TemporaryPreferences()
    let sounds = RecordingSounds()
    let messenger = RecordingMessenger()
    var external = false
    var shown: [Summary] = []
    private(set) var loop: AppLoop!

    var preferences: Preferences { temporary.preferences }
    var requestPath: String { directory + "/request/hold" }
    var statusPath: String { directory + "/status.json" }
    var logPath: String { directory + "/app.log" }

    init(requestFolder: Bool = true) {
        try? FileManager.default.createDirectory(atPath: directory + "/sessions", withIntermediateDirectories: true)
        if requestFolder {
            try? FileManager.default.createDirectory(atPath: directory + "/request", withIntermediateDirectories: true)
        }
        restart()
    }

    deinit { try? FileManager.default.removeItem(atPath: directory) }

    /// A new app over the same files and preferences, as after a crash.
    func restart(now: Date = testStart) {
        let scanner = SessionScanner(directory: directory + "/sessions", processes: {
            [sessionProcess(pid: 100), sessionProcess(pid: 200)]
        })
        loop = AppLoop(
            configuration: .init(requestPath: requestPath, statusPath: statusPath, timeZone: TimeZone(identifier: "UTC")),
            scanner: scanner, externalDisplay: { [unowned self] in self.external },
            preferences: preferences, sounds: sounds, messenger: messenger, log: AppLog(path: logPath),
            now: now, present: { [unowned self] in self.shown.append($0) })
    }

    func session(_ pid: Int32 = 100, _ status: String?, cwd: String = "/work/shop") {
        write(sessionRecord(pid: pid, status: status, cwd: cwd), to: directory + "/sessions/\(pid).json")
    }

    /// The status file as the guard would write it at `second`.
    func status(_ phase: Phase = .idle, lidClosed: Bool = false, lastRun: RunRecord? = nil, at second: TimeInterval = 0) {
        var state = GuardState()
        state.phase = phase
        state.lastRun = lastRun
        let readings = Readings(request: .none, lidClosed: lidClosed, externalDisplay: false,
                                onCharger: false, batteryPercent: 71, heatLevel: 0)
        try? StatusFile.encode(Status(state: state, readings: readings, now: testStart.addingTimeInterval(second)))
            .write(to: URL(fileURLWithPath: statusPath))
    }

    func tick(_ second: TimeInterval) { loop.tick(now: testStart.addingTimeInterval(second)) }
    func request() -> String? { contents(of: requestPath) }
    func log() -> String { contents(of: logPath) ?? "" }
}

private let earlier = RunRecord(lidShutAt: testStart.addingTimeInterval(-2_580), endedAt: testStart.addingTimeInterval(-600),
                                reason: .finished, batteryAtShut: 78, batteryAtEnd: 71)
private let later = RunRecord(lidShutAt: testStart.addingTimeInterval(60), endedAt: testStart.addingTimeInterval(2_100),
                              reason: .tooWarm, batteryAtShut: 78, batteryAtEnd: 70)

// MARK: The request

@Test func aWorkingSessionPutsAHoldInTheRequestFile() {
    let rig = Rig()
    rig.session(100, "busy")
    rig.status()
    rig.tick(0)
    #expect(rig.request() == "v1 hold 1\n")
    #expect(rig.log().contains("idle -> asking working=1"))
}

@Test func anExternalDisplayIsReportedInTheRequest() {
    let rig = Rig()
    rig.external = true
    rig.session(100, "busy")
    rig.tick(0)
    #expect(rig.request() == "v1 hold 1 ext\n")
    #expect(rig.log().contains("external display: in use"))
}

@Test func theDetectorRunsEveryFiveSeconds() {
    let rig = Rig()
    rig.tick(0)
    rig.session(100, "busy")
    rig.tick(1)
    rig.tick(4)
    #expect(rig.request() == nil)
    rig.tick(5)
    #expect(rig.request() == "v1 hold 1\n")
}

@Test func switchingOffInTheMenuReleasesAtTheNextTick() {
    let rig = Rig()
    rig.session(100, "busy")
    rig.tick(0)
    rig.preferences.modeOn = false
    rig.tick(1)
    #expect(rig.request() == "v1 release off\n")
}

@Test func withoutTheGuardsFolderTheAppCarriesOnAndSaysSoOnce() {
    let rig = Rig(requestFolder: false)
    rig.session(100, "busy")
    for second in stride(from: 0.0, through: 20, by: 1) { rig.tick(second) }
    #expect(rig.loop.state.phase == .asking)
    #expect(rig.log().components(separatedBy: "cannot write the request").count == 2)
    #expect(rig.loop.menu.headline == "The guard is not running")

    // The folder appears when the guard is installed. The next due request lands in it.
    try? FileManager.default.createDirectory(atPath: rig.directory + "/request", withIntermediateDirectories: true)
    rig.tick(25)
    #expect(rig.request() == "v1 hold 1\n")
}

@Test func quittingReleasesTheRequest() {
    let rig = Rig()
    rig.session(100, "busy")
    rig.tick(0)
    rig.loop.shutdown()
    #expect(rig.request() == "v1 release off\n")
}

@Test func quittingWithNothingAskedWritesNothing() {
    let rig = Rig()
    rig.tick(0)
    rig.loop.shutdown()
    #expect(rig.request() == nil)
}

// MARK: Sounds and messages

@Test func finishingWithTheLidShutIsHeardAndSent() {
    let rig = Rig()
    rig.preferences.recipient = "+40700000000"
    rig.preferences.messageOn = true
    rig.session(100, "busy")
    rig.status(.holding, lidClosed: true)
    rig.tick(0)
    rig.session(100, "idle")
    rig.status(.holding, lidClosed: true, at: 5)
    rig.tick(5)
    #expect(rig.sounds.played == [.tick, .finished])
    #expect(rig.messenger.sent.map(\.text) == ["lid-awake: Claude finished at 14:00. Mac is going to sleep. Battery 71%."])
    #expect(rig.messenger.sent.first?.recipient == "+40700000000")
    #expect(rig.log().contains("message handed to Messages"))
    #expect(!rig.log().contains("+40700000000"))
}

@Test func withoutARecipientNothingIsSent() {
    let rig = Rig()
    rig.preferences.messageOn = true
    rig.session(100, "busy")
    rig.status(.holding, lidClosed: true)
    rig.tick(0)
    rig.session(100, "idle")
    rig.status(.holding, lidClosed: true, at: 5)
    rig.tick(5)
    #expect(rig.sounds.played == [.tick, .finished])
    #expect(rig.messenger.sent.isEmpty)
}

@Test func aMessageThatCouldNotBeSentIsLogged() {
    let rig = Rig()
    rig.preferences.recipient = "+40700000000"
    rig.messenger.outcome = .timedOut
    rig.loop.send("lid-awake: test")
    #expect(rig.log().contains("message not sent (Messages did not answer in time): lid-awake: test"))
    rig.messenger.outcome = .failed("no account")
    rig.loop.send("lid-awake: test")
    #expect(rig.log().contains("message not sent (no account): lid-awake: test"))
}

@Test func untickedSoundsStaySilent() {
    let rig = Rig()
    rig.preferences.soundsOn = false
    rig.session(100, "busy")
    rig.status(.holding, lidClosed: true)
    rig.tick(0)
    #expect(rig.sounds.played.isEmpty)
}

// MARK: The summary

@Test func theSummaryIsPresentedRememberedAndNotRepeated() {
    let rig = Rig()
    rig.status(lastRun: later, at: 2_400)
    rig.tick(2_400)
    #expect(rig.shown.map(\.lines) == [["Lid shut 14:01 – 14:35. Awake 34 min.", "Stopped: too warm."]])
    #expect(rig.preferences.lastSummaryFor == later.endedAt)
    #expect(rig.preferences.lastRunLine == "34 min, stopped: too warm")
    #expect(rig.loop.menu.icon == .warning)

    rig.status(lastRun: later, at: 2_401)
    rig.tick(2_401)
    // A restarted app does not show it again either.
    rig.restart(now: testStart.addingTimeInterval(2_402))
    rig.status(lastRun: later, at: 2_403)
    rig.tick(2_403)
    #expect(rig.shown.count == 1)
}

@Test func aRunFromBeforeTheAppFirstStartedIsNotNews() {
    let rig = Rig()
    rig.status(lastRun: earlier)
    rig.tick(0)
    #expect(rig.shown.isEmpty)
    #expect(rig.preferences.lastRunLine == nil)
}

@Test func openingTheMenuClearsTheWarning() {
    let rig = Rig()
    rig.status(lastRun: later, at: 2_400)
    rig.tick(2_400)
    #expect(rig.loop.menu.icon == .warning)
    rig.loop.acknowledgeWarning(now: testStart.addingTimeInterval(2_401))
    #expect(rig.loop.menu.icon == .idle)
}

// MARK: Things that go wrong around it

@Test func aStatusFileThatIsNotAStatusCountsAsNoGuard() {
    let rig = Rig()
    write("{ this is not json", to: rig.statusPath)
    rig.session(100, "busy")
    for second in stride(from: 0.0, through: 16, by: 1) { rig.tick(second) }
    #expect(rig.request() == "v1 hold 1\n")
    #expect(rig.loop.menu == MenuModel(icon: .warning, headline: "The guard is not running"))
    #expect(rig.sounds.played.isEmpty)
}

@Test func aLongBusySessionWithoutCaffeinateIsLoggedOnce() {
    let rig = Rig()
    let since = Int((testStart.timeIntervalSince1970 - 700) * 1000)
    let started = Int((testStart.timeIntervalSince1970 - 57) * 1000)
    write(#"{"pid":100,"cwd":"/work/shop","startedAt":\#(started),"status":"busy","statusUpdatedAt":\#(since)}"#,
          to: rig.directory + "/sessions/100.json")
    rig.tick(0)
    rig.tick(5)
    rig.tick(10)
    #expect(rig.log().components(separatedBy: "has said busy for ten minutes").count == 2)
    #expect(rig.request() == "v1 hold 1\n")
}
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `make test 2>&1 | grep -m 3 error:`
Expected: `error: cannot find type 'AppLoop' in scope`

- [ ] **Step 3: Write the implementation**

`Sources/LidAwakeApp/AppLoop.swift`:

```swift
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
    private var disagreeing = Set<Int32>()
    private var requestWriteFailed = false

    init(configuration: Configuration, scanner: SessionScanner, externalDisplay: @escaping () -> Bool,
         preferences: Preferences, sounds: SoundPlaying, messenger: MessageSending, log: AppLog,
         now: Date = Date(), present: @escaping (Summary) -> Void) {
        self.configuration = configuration
        self.scanner = scanner
        self.externalDisplay = externalDisplay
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

        let external = externalDisplay()
        if external != lastExternalDisplay {
            log.write("external display: \(external ? "in use" : "none")", now: now)
            lastExternalDisplay = external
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
            switch outcome {
            case .handedOver: log.write("message handed to Messages: \(text)")
            case .failed(let why): log.write("message not sent (\(why)): \(text)")
            case .timedOut: log.write("message not sent (Messages did not answer in time): \(text)")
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
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `make test 2>&1 | tail -n 1`
Expected: `✔ Test run with 223 tests in 0 suites passed`

- [ ] **Step 5: Commit and push**

```bash
git add Sources/LidAwakeApp/AppLoop.swift Tests/LidAwakeAppTests/AppLoopTests.swift
git commit -m "Add app loop" -m "Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push origin main
```

---

### Task 10: Menu bar, wiring and the dry run together

Spec 5.1 and 5.2, and the dry run of spec section 7. This is the AppKit shell. It has no unit tests: everything it decides is decided in the policy. It is checked by running it.

**Files:**
- Create: `Sources/LidAwakeApp/Displays.swift`, `Sources/LidAwakeApp/MenuBar.swift`, `tools/dry-run-together.sh`
- Modify: `Sources/LidAwakeApp/AppMain.swift` (replace the stand-in with the whole file below), `Makefile` (append the block below)

**Interfaces:**
- Consumes: `AppLoop` (Task 9); `Preferences`, `AppLog`, `AppArguments` (Task 4); `SessionScanner` (Task 6); `SystemSounds` (Task 7); `AppleScriptMessenger`, `PrintingMessenger`, `MessageOutcome` (Task 8); `MenuModel`, `Icon`, `Summary`, `Wording.testMessage` (Tasks 2, 3).
- Produces: `Displays.externalInUse() -> Bool`; `MenuBar(preferences:logPaths:actions:)` with `update(_ model: MenuModel)` and `present(_ summary: Summary)`; the runnable `lid-awake` binary; `make dry-run-app`.

- [ ] **Step 1: Write the display check**

`Sources/LidAwakeApp/Displays.swift`:

```swift
import CoreGraphics

/// Whether an external display is in use. The app reports this in every
/// request, because the guard runs outside the desktop session. Spec 3.2.
enum Displays {
    static func externalInUse() -> Bool {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return false }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &displays, &count) == .success else { return false }
        return displays.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) == 0 }
    }
}
```

- [ ] **Step 2: Write the menu bar**

`Sources/LidAwakeApp/MenuBar.swift`:

```swift
import AppKit
import LidAwakeCore

/// The status item, its menu and the lid-open panel. Spec 5.1 and 5.2.
final class MenuBar: NSObject, NSMenuDelegate {
    struct Actions {
        /// A choice in the menu changed and should take effect now.
        var changed: () -> Void
        /// The menu was opened.
        var opened: () -> Void
        var sendTestMessage: (@escaping (MessageOutcome) -> Void) -> Void
    }

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let preferences: Preferences
    private let logPaths: [String]
    private let actions: Actions

    private let headline = NSMenuItem(title: "Starting", action: nil, keyEquivalent: "")
    private let on = NSMenuItem(title: "On", action: #selector(chooseOn), keyEquivalent: "")
    private let off = NSMenuItem(title: "Off", action: #selector(chooseOff), keyEquivalent: "")
    private let sounds = NSMenuItem(title: "Sounds", action: #selector(toggleSounds), keyEquivalent: "")
    private let message = NSMenuItem(title: "Message my phone", action: #selector(toggleMessage), keyEquivalent: "")
    private let recipient = NSMenuItem(title: "Message recipient…", action: #selector(askRecipient), keyEquivalent: "")
    private let test = NSMenuItem(title: "Send a test message", action: #selector(sendTest), keyEquivalent: "")
    private let lastRun = NSMenuItem(title: "", action: nil, keyEquivalent: "")

    private var shown: MenuModel?
    private var popover: NSPopover?
    /// The summary on show. It stays until the owner clicks it or opens the menu.
    private var summary: Summary?

    init(preferences: Preferences, logPaths: [String], actions: Actions) {
        self.preferences = preferences
        self.logPaths = logPaths
        self.actions = actions
        super.init()

        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        headline.isEnabled = false
        lastRun.isEnabled = false
        let log = NSMenuItem(title: "Show log", action: #selector(showLog), keyEquivalent: "")
        let quit = NSMenuItem(title: "Quit", action: #selector(quit), keyEquivalent: "q")
        for entry in [headline, .separator(), on, off, .separator(), sounds, message, recipient, test,
                      .separator(), lastRun, log, quit] {
            entry.target = self
            menu.addItem(entry)
        }
        item.menu = menu
        render(.idle)
        refreshChoices()
    }

    /// Called on every tick. Redraws only what changed.
    func update(_ model: MenuModel) {
        if model != shown {
            shown = model
            headline.title = model.headline
            render(model.icon)
        }
        refreshChoices()
        showSummaryIfNeeded()
    }

    /// The lid-open panel: shown under the icon and kept until it is clicked.
    func present(_ summary: Summary) {
        self.summary = summary
        popover?.close()
        popover = nil
        showSummaryIfNeeded()
    }

    // MARK: Drawing

    private func render(_ icon: Icon) {
        guard let button = item.button else { return }
        let symbol: String
        var title = ""
        switch icon {
        case .off, .idle: symbol = "cup.and.saucer"
        case .holding(let count):
            symbol = "cup.and.saucer.fill"
            if count > 0 { title = " \(count)" }
        case .warning: symbol = "exclamationmark.triangle.fill"
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "lid-awake")
        image?.isTemplate = true
        button.image = image
        button.title = title
        button.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        button.appearsDisabled = icon == .off
    }

    private func refreshChoices() {
        let hasRecipient = Preferences.isUsable(recipient: preferences.recipient)
        on.state = preferences.modeOn ? .on : .off
        off.state = preferences.modeOn ? .off : .on
        sounds.state = preferences.soundsOn ? .on : .off
        message.state = preferences.messageOn && hasRecipient ? .on : .off
        test.isEnabled = hasRecipient
        if let line = preferences.lastRunLine {
            lastRun.title = "Last lid-shut run: \(line)"
            lastRun.isHidden = false
        } else {
            lastRun.isHidden = true
        }
    }

    /// Called on every tick, so the panel comes back if macOS closed it. Right
    /// after a wake the menu bar is rearranged, which can take the panel with
    /// it; and showing a popover on a view without a window raises an exception.
    private func showSummaryIfNeeded() {
        guard let summary, popover?.isShown != true,
              let button = item.button, button.window?.isVisible == true else { return }

        // One label per line in a stack, with a margin: the panel takes the size of its text.
        let stack = NSStackView(views: summary.lines.map { NSTextField(labelWithString: $0) })
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        let view = ClickView()
        view.onClick = { [weak self] in self?.dismissSummary() }
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -12),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
        ])
        let size = stack.fittingSize
        view.frame = NSRect(x: 0, y: 0, width: size.width + 32, height: size.height + 24)
        let controller = NSViewController()
        controller.view = view

        let popover = NSPopover()
        popover.behavior = .applicationDefined
        popover.contentViewController = controller
        popover.contentSize = view.frame.size
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        self.popover = popover
    }

    private func dismissSummary() {
        summary = nil
        popover?.close()
        popover = nil
    }

    // MARK: The menu

    func menuWillOpen(_ menu: NSMenu) {
        dismissSummary()
        actions.opened()
    }

    @objc private func chooseOn() {
        preferences.modeOn = true
        actions.changed()
    }

    @objc private func chooseOff() {
        preferences.modeOn = false
        actions.changed()
    }

    @objc private func toggleSounds() {
        preferences.soundsOn.toggle()
        actions.changed()
    }

    @objc private func toggleMessage() {
        if !Preferences.isUsable(recipient: preferences.recipient) {
            // Ticking it for the first time is how the recipient gets entered.
            askRecipient()
            return
        }
        preferences.messageOn.toggle()
        actions.changed()
    }

    @objc private func askRecipient() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Where should lid-awake send its messages?"
        alert.informativeText = "Your own phone number or Apple ID email, as you would type it in Messages."
            + " It is kept on this Mac only."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = preferences.recipient
        field.placeholderString = "+40…"
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard Preferences.isUsable(recipient: field.stringValue) else {
            say("That does not look like a phone number or an email address.", "Nothing was changed.")
            return
        }
        preferences.recipient = field.stringValue
        preferences.messageOn = true
        actions.changed()
    }

    @objc private func sendTest() {
        actions.sendTestMessage { [weak self] outcome in
            let detail: String
            switch outcome {
            case .handedOver: return
            case .failed(let why): detail = why
            case .timedOut:
                detail = "Messages did not answer in 20 seconds. If macOS asked for permission to control Messages,"
                    + " allow it and try again."
            }
            // The outcome arrives on the main queue. A dialog opened from inside it would
            // hold that queue for as long as it is up, so it is opened from the run loop.
            RunLoop.main.perform(inModes: [.common]) {
                self?.say("The test message was not sent.", detail)
            }
        }
    }

    @objc private func showLog() {
        for path in logPaths where FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func say(_ message: String, _ detail: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        alert.runModal()
    }
}

/// A view that reports a click anywhere on it.
private final class ClickView: NSView {
    var onClick: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }
}
```

- [ ] **Step 3: Replace the stand-in entry point**

`Sources/LidAwakeApp/AppMain.swift`, whole file:

```swift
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
            externalDisplay: Displays.externalInUse, preferences: preferences,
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
```

- [ ] **Step 4: Add the dry-run target**

Append to `Makefile` (recipe lines start with a tab):

```make
# --- the app (you) -----------------------------------------------------------

# Extra app arguments for a dry run, e.g. make dry-run-app APP_ARGS="--sessions-dir /tmp/s"
APP_ARGS ?=

.PHONY: dry-run-app

# Meets `make dry-run` in its temporary folder. Sends no message.
dry-run-app:
	swift run lid-awake --dry-run $(APP_ARGS)
```

- [ ] **Step 5: Write the scripted dry run**

`tools/dry-run-together.sh` (make it executable with `chmod +x`):

```bash
#!/bin/bash
# Runs the dry-run guard and the dry-run app together against one made-up
# working session, without root and without touching the sleep switch
# (spec section 7).
#
#   tools/dry-run-together.sh
#
# The guard is told the lid is shut. The made-up session works for 20
# seconds. Expect a soft tick every ten seconds and one falling tone from
# the speakers. It takes about two minutes and ends with PASS or FAIL.
set -u
cd "$(dirname "$0")/.."

swift build 2>&1 | tail -n 1
WORK="$(mktemp -d -t lid-awake-together)"
SUITE=com.simonaoancea.lid-awake.dry-run
mkdir -p "$WORK/sessions" "$WORK/run"
defaults delete "$SUITE" 2>/dev/null

GUARD=""
APP=""
cleanup() {
  [ -n "$APP" ] && kill "$APP" 2>/dev/null
  [ -n "$GUARD" ] && kill "$GUARD" 2>/dev/null
  defaults delete "$SUITE" 2>/dev/null
}
trap cleanup EXIT

# A session record like Claude Code's, pointing at a process that really runs.
sleep 20 &
SESSION=$!
STARTED="$(LC_ALL=C TZ=UTC ps -o lstart= -p "$SESSION" | sed 's/ *$//')"
NOW_MS="$(( $(date +%s) * 1000 ))"
echo "{\"pid\":$SESSION,\"cwd\":\"/work/nothing-threw\",\"startedAt\":$NOW_MS,\"procStart\":\"$STARTED\",\"status\":\"busy\",\"statusUpdatedAt\":$NOW_MS}" \
  > "$WORK/sessions/$SESSION.json"

.build/debug/lid-awake-guard --dry-run --run-dir "$WORK/run" --fake lid=shut,battery=80 > "$WORK/guard.log" 2>&1 &
GUARD=$!
sleep 1
.build/debug/lid-awake --dry-run --run-dir "$WORK/run" --sessions-dir "$WORK/sessions" > "$WORK/app.log" 2>&1 &
APP=$!

echo "Running. The session works for 20s, then the app waits 60s before it releases."
sleep 100

# The lid opens: the dry-run guard cannot change its lid, so its last status
# is rewritten by hand with the lid open, as the real guard would write it.
kill "$GUARD"; GUARD=""
sleep 1
/usr/bin/python3 - "$WORK/run/status.json" <<'PY'
import json, os, sys, time
path = sys.argv[1]
status = json.load(open(path))
status["lidClosed"] = False
status["updatedAt"] = time.time() + 3
status.pop("lidShutSince", None)
json.dump(status, open(path + ".new", "w"))
os.rename(path + ".new", path)
PY
sleep 4

echo
echo "Guard:"; grep -v "would run pmset sleepnow" "$WORK/guard.log" | sed 's/^/  /'
echo "App:"; sed 's/^/  /' "$WORK/app.log"
echo

failed=0
expect() {
  if grep -q "$2" "$1"; then echo "ok    $3"; else echo "FAIL  $3"; failed=1; fi
}
expect "$WORK/guard.log" "idle -> holding" "the guard held when the session was working"
expect "$WORK/app.log" "asking -> grace" "the app noticed the work had stopped"
expect "$WORK/app.log" "sound: finished" "the falling tone played with the lid shut"
expect "$WORK/app.log" "grace -> idle" "the app released after the grace period"
expect "$WORK/guard.log" "holding -> idle reason=finished lid=shut" "the guard ended the run as finished"
expect "$WORK/guard.log" "would run pmset sleepnow" "the guard asked for sleep"
expect "$WORK/app.log" "summary: Lid shut .* Claude finished at " "the summary appeared when the lid opened"
if [ "$failed" = 0 ]; then echo "PASS"; else echo "FAIL (logs are in $WORK)"; fi
exit "$failed"
```

- [ ] **Step 6: Build, test, and run the two together**

Run: `make test 2>&1 | tail -n 1`
Expected: `✔ Test run with 223 tests in 0 suites passed`

Run: `tools/dry-run-together.sh`
Expected: about two minutes, a soft tick every ten seconds while the made-up session works and during the grace period, one falling tone, then seven `ok` lines and `PASS`.

- [ ] **Step 7: Look at it**

Run `make dry-run-app` in one terminal. A cup-and-saucer icon appears in the menu bar. Take a screenshot with `screencapture -x <file>` and read it: the icon is there. Stop it with Ctrl-C.

- [ ] **Step 8: Commit and push**

```bash
git add Sources/LidAwakeApp/Displays.swift Sources/LidAwakeApp/MenuBar.swift Sources/LidAwakeApp/AppMain.swift Makefile tools/dry-run-together.sh
git commit -m "Add menu bar, summary panel and the dry run together" -m "Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push origin main
```

---

### Task 11: The app bundle, the login item and install

Spec section 6. The app half needs no password: everything goes into the owner's own folders. `make install` and `make uninstall` do both halves.

**Files:**
- Create: `support/make-app.sh`, `support/make-agent-plist.sh`
- Modify: `Makefile` (append the block below; and one line in `install-guard`)

**Interfaces:**
- Consumes: the `lid-awake` release binary (Task 10).
- Produces: `make app`, `make install-app`, `make uninstall-app`, `make install`, `make uninstall`; the installed app, running, restarted by macOS if it crashes.

- [ ] **Step 1: Write the bundle script**

`support/make-app.sh` (executable):

```bash
#!/bin/bash
# Assembles lid-awake.app around the built binary and signs it for this Mac.
#
#   support/make-app.sh <built binary> <output folder>
#
# The result is <output folder>/lid-awake.app. It is signed locally, without a
# developer identity, so macOS asks again for permission to control Messages
# after every rebuild.
set -eu

if [ $# -ne 2 ]; then
  echo "usage: $0 <built binary> <output folder>" >&2
  exit 64
fi
BINARY="$1"
APP="$2/lid-awake.app"
if [ ! -x "$BINARY" ]; then
  echo "There is no built binary at $BINARY. Run make build first." >&2
  exit 66
fi

BUNDLE_ID=com.simonaoancea.lid-awake
BUDDY=/usr/libexec/PlistBuddy
PLIST="$APP/Contents/Info.plist"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BINARY" "$APP/Contents/MacOS/lid-awake"
"$BUDDY" \
  -c "Add :CFBundleIdentifier string $BUNDLE_ID" \
  -c "Add :CFBundleName string lid-awake" \
  -c "Add :CFBundleExecutable string lid-awake" \
  -c "Add :CFBundlePackageType string APPL" \
  -c "Add :CFBundleShortVersionString string 1.0" \
  -c "Add :CFBundleVersion string 1" \
  -c "Add :LSMinimumSystemVersion string 14.0" \
  -c "Add :LSUIElement bool true" \
  -c "Add :NSAppleEventsUsageDescription string lid-awake sends you a message when Claude stops while the lid is shut." \
  "$PLIST" >/dev/null
/usr/bin/plutil -lint "$PLIST" >/dev/null
/usr/bin/codesign --force --sign - "$APP" 2>/dev/null
/usr/bin/codesign --verify "$APP"
echo "$APP"
```

- [ ] **Step 2: Write the login item script**

`support/make-agent-plist.sh` (executable):

```bash
#!/bin/bash
# Writes the app's login item: a launch file that starts the app at login and
# restarts it if it crashes.
#
#   support/make-agent-plist.sh <path of the app's binary> <error log> <output file>
set -eu

if [ $# -ne 3 ]; then
  echo "usage: $0 <path of the app's binary> <error log> <output file>" >&2
  exit 64
fi
BINARY="$1"
ERROR_LOG="$2"
OUTPUT="$3"

LABEL=com.simonaoancea.lid-awake
BUDDY=/usr/libexec/PlistBuddy

rm -f "$OUTPUT"
# KeepAlive with SuccessfulExit false: a crash is restarted, Quit in the menu is not.
# ProcessType Interactive: macOS does not slow the app down as background work.
"$BUDDY" \
  -c "Add :Label string $LABEL" \
  -c "Add :ProgramArguments array" \
  -c "Add :ProgramArguments: string $BINARY" \
  -c "Add :RunAtLoad bool true" \
  -c "Add :KeepAlive dict" \
  -c "Add :KeepAlive:SuccessfulExit bool false" \
  -c "Add :ProcessType string Interactive" \
  -c "Add :LimitLoadToSessionType string Aqua" \
  -c "Add :AssociatedBundleIdentifiers array" \
  -c "Add :AssociatedBundleIdentifiers: string $LABEL" \
  -c "Add :StandardErrorPath string $ERROR_LOG" \
  "$OUTPUT" >/dev/null
/usr/bin/plutil -lint "$OUTPUT" >/dev/null
```

- [ ] **Step 3: Add the install targets**

Append to `Makefile`:

```make
APP_LABEL := com.simonaoancea.lid-awake
APP := $(HOME)/Applications/lid-awake.app
APP_PLIST := $(HOME)/Library/LaunchAgents/$(APP_LABEL).plist
APP_ERRORS := $(HOME)/Library/Logs/lid-awake.err

.PHONY: app install-app uninstall-app install uninstall

app: build
	support/make-app.sh .build/release/lid-awake .build

# No password needed: everything goes into your own folders.
install-app: app
	-launchctl bootout gui/$$(id -u)/$(APP_LABEL) 2>/dev/null
	mkdir -p "$(HOME)/Applications" "$(HOME)/Library/LaunchAgents" "$(HOME)/Library/Logs"
	rm -rf "$(APP)"
	cp -R .build/lid-awake.app "$(APP)"
	support/make-agent-plist.sh "$(APP)/Contents/MacOS/lid-awake" "$(APP_ERRORS)" "$(APP_PLIST)"
	sleep 1
	launchctl bootstrap gui/$$(id -u) "$(APP_PLIST)"
	sleep 3
	tail -n 3 "$(HOME)/Library/Logs/lid-awake.log"

uninstall-app:
	-launchctl bootout gui/$$(id -u)/$(APP_LABEL) 2>/dev/null
	rm -rf "$(APP)"
	rm -f "$(APP_PLIST)" "$(HOME)/Library/Logs/lid-awake.log" "$(HOME)/Library/Logs/lid-awake.log.1" "$(APP_ERRORS)"
	-defaults delete $(APP_LABEL) 2>/dev/null

# --- both --------------------------------------------------------------------

install: install-app install-guard

uninstall: uninstall-app uninstall-guard
```

In the existing `install-guard` target, remove the old status file before the new guard starts, so the status printed at the end is the new guard's. After the line `sleep 1` that follows `bootout`, add:

```make
	sudo rm -f /var/run/lid-awake/status.json
```

- [ ] **Step 4: Assemble and inspect**

Run: `make app && /usr/libexec/PlistBuddy -c Print .build/lid-awake.app/Contents/Info.plist && codesign -dv .build/lid-awake.app 2>&1 | grep -E "Identifier|Signature"`
Expected: `LSUIElement = true`, `CFBundleIdentifier = com.simonaoancea.lid-awake`, `Identifier=com.simonaoancea.lid-awake`, `Signature=adhoc`.

- [ ] **Step 5: Install the app**

Run: `make install-app`
Expected: the last lines are the app's log, ending in `started` and `external display: none`. macOS shows a "Background Items Added" notice. The cup icon is in the menu bar.

Run: `launchctl print gui/$(id -u)/com.simonaoancea.lid-awake | grep -E "state|pid"` and `cat /var/run/lid-awake/request/hold; tail -n 3 /var/log/lid-awake.log`
Expected: `state = running`. Because the installing session is itself working, the request reads `v1 hold 1` and the guard's log ends with `idle -> holding`.

- [ ] **Step 6: Check that macOS restarts it**

Run: `pkill -9 -x lid-awake; sleep 12; pgrep -x lid-awake && tail -n 4 /var/log/lid-awake.log`
Expected: a new process id; the guard's log shows no `toolProblem` line after the kill.

- [ ] **Step 7: Commit and push**

```bash
git add support/make-app.sh support/make-agent-plist.sh Makefile
git commit -m "Add app bundle, login item, install and uninstall" -m "Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push origin main
```

---

### Task 12: README, results and the spec

**Files:**
- Modify: `README.md` (whole file below), `docs/lid-test-results.md` (append), `docs/superpowers/specs/2026-12-22-lid-awake-design.md` (the edits below)

- [ ] **Step 1: Replace the README**

`README.md`, whole file:

````markdown
# lid-awake

A menu bar app that stops your MacBook sleeping when you close the lid, for as
long as Claude Code is still working. When the work is done, the battery is
low or the Mac gets warm, it lets the Mac sleep, and tells you what happened.

It is built for one person's MacBook (Apple silicon, macOS 27) and is not a
packaged product. Read "Things to know" before installing it on yours.

## What it does

- **Holds.** While at least one Claude Code session is running a turn, the Mac
  stays awake with the lid shut. A session waiting at the prompt does not count.
- **Lets go.** One minute after the last session stops, the Mac sleeps.
- **Stops for safety**, whatever the sessions are doing:

  | Rule | Stops when |
  |---|---|
  | Battery | on battery at 20% or less |
  | Heat | macOS reports heat level 2 or more; or level 1 or more for 3 minutes on battery |
  | Time | the lid has been shut for 2 hours |
  | App silent | the app has not asked for 30 seconds |

- **Tells you.** A summary under the menu bar icon when you open the lid. With
  the lid shut: a soft tick every ten seconds while it holds, a falling tone
  when Claude finishes or waits for your answer, three beeps on a safety stop.
  And, if you set it up, an iMessage to your own phone for each stop.

## How it is built

Two parts. A small guard runs as root, owns the `disablesleep` power setting
and enforces the safety stops. The menu bar app runs as you, watches Claude
Code's session records and asks the guard to hold. If the app crashes or
hangs, the guard stops holding within 30 seconds.

- `Sources/LidAwakeCore`: every decision rule, as pure functions with tests.
- `Sources/LidAwakeGuard`: the root guard.
- `Sources/LidAwakeApp`: the menu bar app.
- `tools/`: scripts for checking it on a real lid.
- `docs/superpowers/specs/`: the design.
- `docs/lid-test-results.md`: what was measured on the Mac this was built on.

## Things to know

- **The guard owns `disablesleep`.** If anything else turns that setting on,
  the guard turns it back off within five seconds, even when lid-awake is Off.
  Other tools that rely on it stop working while the guard is installed.
- **It reads Claude Code's own bookkeeping** (`~/.claude/sessions/*.json`),
  which is not a public interface and can change in any release. If the format
  changes, lid-awake stops holding; it does not hold for ever.
- **The app is signed for your Mac only.** After every rebuild macOS asks again
  whether lid-awake may control Messages. Use "Send a test message" once after
  each install, at your desk: nobody can click "Allow" with the lid shut.
- **Heat.** How the heat rules behave under load has not been measured yet. Do
  that before using it in a bag.
- **Two faults at once are not recovered.** If the guard crashes while the lid
  is shut and the app is gone too, the Mac stays awake.
- **A charger that cannot keep up.** The battery rule does not apply while the
  Mac reports that it is on a charger, even if the battery is draining.

## Install

Needs the Swift command line tools (`xcode-select --install`). No Xcode.

    make install      # the app, then the guard; asks for your password once
    make uninstall    # removes both and turns the switch off

Run both as yourself, not with `sudo`. The two halves can also be installed on
their own: `make install-app` (no password) and `make install-guard`.

Then click the cup in the menu bar:

- **On / Off.** Off behaves as if lid-awake were not installed.
- **Sounds.**
- **Message my phone.** The first time, it asks where to send: your own number
  or Apple ID email. It is kept in your preferences on this Mac only.
- **Send a test message.** Do this once after every install.
- **Show log.** The app's log and the guard's.

## Build and test

    make test                    # the unit tests
    tools/dry-run-together.sh    # the real app against a dry-run guard, about two minutes

## License

MIT. See [LICENSE](LICENSE).
````

- [ ] **Step 2: Record what was checked without the lid**

Read the sampler's log first. It holds every change of the executing session's `status`, `waitingFor` and `statusUpdatedAt` since the plan was written. Two things matter: the longest unbroken `busy`, and whether `busy` ever drops to `idle` for a moment inside one stretch of work.

If it does drop, the app would play the falling tone and send "Claude finished" too early. In that case, before going on: add a rule to `AppPolicy` that work only counts as stopped when two scans in a row, five seconds apart, find nothing working; write its test first (`aMomentWithoutWorkIsNotTheEndOfTheWork`); and note it in the spec as a tenth addition.

Append to `docs/lid-test-results.md`, with the row "A long stretch of work" filled in from the sampler's log:

````markdown
## App plan: what was checked without the lid

Checked on 23 Dec 2026 with Claude Code 2.1.322.

| What | Observed |
|---|---|
| Status values | `busy` and `idle` seen in `~/.claude/sessions/*.json`. `waiting`, with a `waitingFor` field, read from the program's own text; not seen live at this point. |
| A long tool call | The session's record stayed `busy`, with `statusUpdatedAt` unchanged, through a 12-second tool call. |
| A long stretch of work | (from the sampler's log: the longest unbroken `busy`, and any drop to `idle` inside one stretch of work) |
| `caffeinate` | A working session had one `caffeinate -i -t 300` child. |
| Process start | The record's `procStart` is `ps -o lstart=` in the C locale and UTC, e.g. `Wed Dec 23 06:37:07 2026`. |
| Dry run together | `tools/dry-run-together.sh` printed seven `ok` lines and `PASS`: the guard held, the app released 60 s after the made-up session ended, the guard ended the run as `finished` and asked for sleep, and the summary appeared when the lid was reported open. |
| Menu and panel | Photographed in a dry run: the icon, the menu with all its items, and the two-line summary panel under the icon. |
````

- [ ] **Step 3: Bring the spec in line**

Each edit below is one of the nine additions listed at the top of this plan, or a fact checked on the target Mac.

**Edit 1: The status line**

Before:

````text
Status: design approved in conversation, section by section. This file is the written version for review.
````

After:

````text
Status: design approved in conversation, section by section. This file is the written version for review. On 23 Dec 2026 sections 4.3, 4.4, 5.1 to 5.4 and 9 were brought in line with the app plan; those sentences are marked "(app plan)" and are the author's additions.
````

**Edit 2: 4.3 Detector: how a process is matched, and a record caught half-written**

Before:

````text
  - A record whose process is gone, or whose process start time does not match the record, is ignored.
````

After:

````text
  - A record whose process is gone, or whose process start time does not match the record, is ignored. The start is compared with the record's `procStart`; when that cannot be read, the process must have started no later than the session did. (app plan)
  - A record that cannot be read for a moment keeps its last value for 15 seconds, so a file caught half-written does not look like the end of the work. (app plan)
````

**Edit 3: 4.3 Requester: Off, quitting, and how the file is written**

Before:

````text
- **Requester.** While the mode is On and a session is working, or the grace period is running, it rewrites the request every 5 seconds. Otherwise it writes a release once.
````

After:

````text
- **Requester.** While the mode is On and a session is working, or the grace period is running, it rewrites the request every 5 seconds. Otherwise it writes a release once. Switching to Off, or quitting, writes `release off` once. Every write goes to a second file that is renamed over the request. (app plan)
````

**Edit 4: 4.3 Reporter: where the lid state comes from**

Before:

````text
- **Reporter.** The menu bar state, the lid-open summary, the sounds and the iMessage (section 5).
````

After:

````text
- **Reporter.** The menu bar state, the lid-open summary, the sounds and the iMessage (section 5). The app takes the lid state from the guard's status file. A status older than 20 seconds means the guard is not running: the menu says so, and nothing is played or sent. (app plan)
````

**Edit 5: 4.3 Restart: one copy only**

Before:

````text
- **Restart.** macOS restarts the app if it crashes, so a crash normally heals itself before the guard's 30-second timeout.
````

After:

````text
- **Restart.** macOS restarts the app if it crashes, so a crash normally heals itself before the guard's 30-second timeout. A second copy of the app exits at once. (app plan)
````

**Edit 6: 4.4 Files: the app's log**

Before:

````text
| `/var/log/lid-awake.log` | root | guard | One line per state change, capped at 1 MB |
````

After:

````text
| `/var/log/lid-awake.log` | root | guard | One line per state change, capped at 1 MB |
| `~/Library/Logs/lid-awake.log` | the user | app | One line per change of what the app asks for, per sound other than the tick, per message and per summary; capped at 1 MB (app plan) |
````

**Edit 7: 5.1 Menu: two more items**

Before:

````text
  ✓ Message my phone
  ───────────────────────────────
  Last lid-shut run: 43 min, Claude finished 14:10
````

After:

````text
  ✓ Message my phone
    Message recipient…
    Send a test message
  ───────────────────────────────
  Last lid-shut run: 43 min, Claude finished 14:10
````

**Edit 8: 5.1 Menu: the icon**

Before:

````text
  Show log
  Quit
```

### 5.2 Summary on opening the lid
````

After:

````text
  Show log
  Quit
```

The icon is the system's cup-and-saucer symbol: outline when nothing is working, dimmed when Off, filled while holding. After a safety stop it is a warning triangle until the menu is opened. The same triangle shows while the guard is not running or the battery rule blocks a hold. (app plan)

### 5.2 Summary on opening the lid
````

**Edit 9: 5.2 Summary: the panel comes back**

Before:

````text
A small panel under the icon, shown when the lid opens after a lid-shut run and kept until clicked:
````

After:

````text
A small panel under the icon, shown when the lid opens after a lid-shut run and kept until clicked. If macOS closes it while rearranging the menu bar after a wake, the app shows it again (app plan):
````

**Edit 10: 5.3 Sounds: the first tick**

Before:

````text
| Still holding | a soft tick every 10 seconds |
````

After:

````text
| Still holding | a soft tick every 10 seconds; the first as soon as the guard reports holding with the lid shut (app plan) |
````

**Edit 11: 5.4 iMessage: setup**

Before:

````text
- Setup: the recipient is entered once in the app. macOS asks once
````

After:

````text
- Setup: the recipient is entered once in the app, under "Message my phone". "Send a test message" sends one text at once, so that macOS asks for its permission at the desk and not with the lid shut (app plan). macOS asks once
````

**Edit 12: 9 Risks: what is now known about the session records**

Before:

````text
- **`waiting` is assumed.** The `busy` and `idle` values were observed on the target Mac. The value written during a permission prompt is assumed to be `waiting` and is checked in build step 4. If it is something else, a waiting session is reported as "finished" until the rule is corrected.
- **Long tool calls.** Whether a session stays `busy` for the whole of a long-running command is checked in build step 4.
````

After:

````text
- **Status values.** Claude Code 2.1.322 writes `busy`, `idle` and `waiting`. The first two were observed on the target Mac. `waiting`, with a `waitingFor` field, was read from the program's own text and is checked live in the app plan's lid check A. If it turns out to be something else, a waiting session is reported as "finished" until the rule is corrected. (app plan)
- **Long tool calls.** Checked while the app plan was executed; `docs/lid-test-results.md` says what was seen. (app plan)
````

- [ ] **Step 4: Commit and push**

```bash
git add README.md docs/lid-test-results.md docs/superpowers/specs/2026-12-22-lid-awake-design.md
git commit -m "Describe the app and align the spec with the app plan" -m "Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push origin main
```

---

### Task 13: Lid checks with the owner

Spec section 7. Only a person can shut the lid. Three things are hers here: one setup, two lid checks. The agent gives them one at a time, and reads the logs itself afterwards.

Spec lid test 3 (the app gone, the Mac asleep within about 35 seconds) is not repeated. It tests the guard, it passed on the real lid in the guard plan (check C, reason `toolProblem`), and the guard has not changed. What the app adds to it, releasing the request when it quits, is covered by `quittingReleasesTheRequest`. Spec lid test 1, a normal finish, is the ending of both heat runs in Task 14.

**Files:**
- Create: `tools/app-lid-check.sh`
- Modify: `docs/lid-test-results.md` (append the results)

- [ ] **Step 1: Write the watcher**

`tools/app-lid-check.sh` (executable):

```bash
#!/bin/bash
# Watches a lid check of the installed app and guard (spec section 7).
#
#   tools/app-lid-check.sh <seconds> [kill]
#
# Run it from a Claude Code session: the session counts as working for as
# long as this runs, so the app asks the guard to hold. Shut the lid after it
# starts. It ends after <seconds>, or 20 seconds after the lid is opened
# again, whichever comes first.
#
# With `kill` it kills the app once, 20 seconds after the lid shuts. macOS
# must restart it and the Mac must stay held (spec section 7, lid test 2).
#
# At the end it reports when the Mac slept and what the guard and app logged.
set -u

usage() {
  echo "usage: $0 <seconds> [kill]" >&2
  exit 64
}
RUN_FOR="${1:-}"
KILL="${2:-}"
case "$RUN_FOR" in ''|*[!0-9]*) usage ;; esac
case "$KILL" in ''|kill) ;; *) usage ;; esac

STATUS="${LID_AWAKE_STATUS:-/var/run/lid-awake/status.json}"
GUARD_LOG="${LID_AWAKE_LOG:-/var/log/lid-awake.log}"
APP_LOG="${LID_AWAKE_APP_LOG:-$HOME/Library/Logs/lid-awake.log}"

lid_is_shut() {
  /usr/sbin/ioreg -r -k AppleClamshellState -d 1 | grep -q '"AppleClamshellState" = Yes'
}

LOG="$(mktemp -t app-lid-check)"
start=$(date +%s)
shut_at=""
opened_at=""
killed_at=""
echo "Watching for ${RUN_FOR}s from $(date +%H:%M:%S). Shut the lid now."
while :; do
  now=$(date +%s)
  if lid_is_shut; then lid=shut; else lid=open; fi
  echo "$now $lid" >> "$LOG"
  if [ "$lid" = shut ] && [ -z "$shut_at" ]; then shut_at=$now; fi
  if [ -n "$shut_at" ] && [ "$lid" = open ] && [ -z "$opened_at" ]; then opened_at=$now; fi
  if [ "$KILL" = kill ] && [ -n "$shut_at" ] && [ -z "$killed_at" ] && [ $((now - shut_at)) -ge 20 ]; then
    killed_at=$now
    pkill -9 -x lid-awake && echo "$now killed-app" >> "$LOG"
  fi
  if [ -n "$opened_at" ] && [ $((now - opened_at)) -ge 20 ]; then break; fi
  if [ $((now - start)) -ge "$RUN_FOR" ]; then break; fi
  sleep 1
done

echo
read -r gap gap_start <<<"$(awk '$2 == "shut" || $2 == "open" { if (seen && $1 - prev > max) { max = $1 - prev; at = prev } prev = $1; seen = 1 }
                               END { print max + 0, at + 0 }' "$LOG")"
if [ -z "$shut_at" ]; then
  echo "The lid was never shut."
elif [ -z "$opened_at" ]; then
  echo "Lid shut $((shut_at - start))s after the start and still shut at the end, $((now - shut_at))s later."
else
  echo "Lid shut $((shut_at - start))s after the start, for $((opened_at - shut_at))s."
fi
if [ -n "$killed_at" ]; then
  echo "Killed the app $((killed_at - start))s after the start. Running now: $(pgrep -x lid-awake | tr '\n' ' ')"
fi
if [ "$gap" -gt 10 ]; then
  echo "The Mac was asleep for ${gap}s, starting $((gap_start - start))s after the start."
else
  echo "The Mac did not sleep (longest silence ${gap}s)."
fi
echo
echo "Guard's last run:"
/usr/bin/plutil -extract lastRun json -o - "$STATUS" 2>/dev/null || echo "(no last run recorded)"
echo
echo
echo "Guard log since the start:"
awk -v from="$(date -u -r "$start" +%Y-%m-%dT%H:%M:%SZ)" '$1 >= from' "$GUARD_LOG" 2>/dev/null | tail -n 30
echo
echo "App log since the start:"
awk -v from="$(date -u -r "$start" +%Y-%m-%dT%H:%M:%SZ)" '$1 >= from' "$APP_LOG" 2>/dev/null | tail -n 30
echo "Check log: $LOG"
```

Run: `tools/app-lid-check.sh 4`
Expected: "The lid was never shut." and the two log sections.

- [ ] **Step 2: OWNER, the Messages setup**

Why: macOS asks for permission the first time the app sends, and nobody can click "Allow" with the lid shut.

1. Click the cup icon in the menu bar, choose **Message my phone**, type your own number or Apple ID email, **Save**.
2. Click the icon again, choose **Send a test message**. macOS asks whether lid-awake may control Messages: **Allow**.
3. Say whether "lid-awake: test message. Stop reports will arrive here." arrived on the phone.

The agent then reads `~/Library/Logs/lid-awake.log`. Expected: `message handed to Messages: lid-awake: test message.` If macOS showed no dialog and the log says the send failed, the agent fixes the script in `Messenger.swift` test-first and the owner repeats point 2.

- [ ] **Step 3: Check A, a session that waits for an answer, and an app that is killed (spec lid tests 1 and 2)**

The agent starts `tools/app-lid-check.sh 150 kill` as a foreground command and tells the owner: **shut the lid now; open it when the message reaches your phone plus about a minute, or after five minutes if nothing arrives.**

While the lid is shut: ticks every ten seconds; 20 s after the lid shuts the watcher kills the app and macOS restarts it. When the command ends the agent asks the owner a question with the question tool, which should put its session into `waiting`: the falling tone plays, the message "Claude is waiting for your answer in …" is sent, and a minute later the Mac sleeps.

After the lid opens the owner answers the question: did she hear ticks, hear the falling tone, get the message, see the summary panel.

The agent then checks, from `/var/log/lid-awake.log`, `~/Library/Logs/lid-awake.log` and `pmset -g log | grep -E "Sleep|Wake" | tail`:

| What | Expected |
|---|---|
| Guard held with the lid shut | `idle -> holding`, then no `toolProblem` line around the kill |
| App restarted | a second `started` line about 20 s after the lid shut |
| Display state | no `external display: in use` line; guard lines say `lid=shut` |
| Waiting seen | app: `asking -> grace working=0 waiting=1 lid=shut`, `sound: finished`, `message handed to Messages: lid-awake: Claude is waiting` |
| Release and sleep | guard: `holding -> idle reason=waiting lid=shut`; power log: a sleep within 10 s of it |
| Summary | app: `summary: Lid shut … Claude is waiting for your answer in …` |

If the session stays `busy` while the question is up (no tone, no message, the Mac awake after five minutes), that is a finding about Claude Code, not a failure of lid-awake: record it, and change the spec's "waiting on a permission prompt or question" to what was seen.

- [ ] **Step 4: Check B, a safety stop and the latch (spec lid test 4)**

**OWNER**, in her own Terminal window, in `~/Projects/lid-awake`: `make install-guard GUARD_ARGS="--time-limit 60"` (asks for the password). Expected last lines: a status with `"phase" : "idle"` or `"holding"`.

The agent starts `tools/app-lid-check.sh 400` as a foreground command and tells the owner: **shut the lid now; about a minute later you hear three beeps; open the lid half a minute after them.**

Expected, from the logs:

| What | Expected |
|---|---|
| Stop | guard: `holding -> notice reason=timeLimit` about 65 s after the lid shut, `notice -> stopped reason=timeLimit` 15 to 20 s later |
| Announcement | app: `sound: stop`, `message handed to Messages: lid-awake: stopped at …, time limit. 1 session was still working.` |
| Sleep | the watcher reports the Mac asleep from about 85 s after the lid shut |
| **Latch release** | after the lid opens: guard `stopped -> idle`, then `idle -> holding`, because the watcher is still running |
| Summary | app: `summary: Lid shut … Stopped: time limit. 1 session was still working.`; the icon is the warning triangle until the menu is opened |

**OWNER**, same window: `make install-guard` (password). Expected: the status again; `ps -o args= -p $(pgrep -f lid-awake.guard)` shows no `--time-limit`.

- [ ] **Step 5: Record the results**

Append to `docs/lid-test-results.md` a section `## App plan: lid checks` with one table row per check: what was expected, the log lines that showed it, and pass or fail. Copy the lines from the logs; do not paraphrase them. Never copy the recipient.

- [ ] **Step 6: Commit and push**

```bash
git add tools/app-lid-check.sh docs/lid-test-results.md
git commit -m "Record lid checks of the installed app" -m "Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push origin main
```

---

### Task 14: Heat log

Spec section 7. Two runs of about ten minutes under load with the lid shut on a desk: on battery, then on the charger. Before this the tool must not be used in a bag.

**Files:**
- Create: `tools/heat-load.sh`
- Modify: `docs/lid-test-results.md` (replace the "Task 11: heat under load" section's text), `README.md` (the heat sentence)

- [ ] **Step 1: Write the load script**

`tools/heat-load.sh` (executable):

```bash
#!/bin/bash
# Loads every core for the heat log (spec section 7).
#
#   tools/heat-load.sh <seconds>
#
# Run it from a Claude Code session, so that the session counts as working
# and the app asks the guard to hold. Shut the lid after it starts and leave
# the Mac on a desk. The guard logs every change of the heat level; this
# prints those lines at the end.
set -u

RUN_FOR="${1:-}"
case "$RUN_FOR" in ''|*[!0-9]*) echo "usage: $0 <seconds>" >&2; exit 64 ;; esac

GUARD_LOG="${LID_AWAKE_LOG:-/var/log/lid-awake.log}"
CORES=$(/usr/sbin/sysctl -n hw.ncpu)
PIDS=""
stop_load() {
  for pid in $PIDS; do kill "$pid" 2>/dev/null; done
}
trap stop_load EXIT
trap 'exit 130' INT TERM

start=$(date +%s)
echo "Loading $CORES cores for ${RUN_FOR}s from $(date +%H:%M:%S). $(pmset -g batt | tail -n 1 | cut -f2)"
for _ in $(seq "$CORES"); do
  yes > /dev/null &
  PIDS="$PIDS $!"
done
# By the clock, not by counting sleeps: a Mac that slept in between must not run the load again.
while [ $(( $(date +%s) - start )) -lt "$RUN_FOR" ]; do sleep 5; done
stop_load

echo "Load ended at $(date +%H:%M:%S), $(( $(date +%s) - start ))s after the start. $(pmset -g batt | tail -n 1 | cut -f2)"
echo
echo "Guard log since the start:"
awk -v from="$(date -u -r "$start" +%Y-%m-%dT%H:%M:%SZ)" '$1 >= from' "$GUARD_LOG" 2>/dev/null | tail -n 40
```

Run: `tools/heat-load.sh 6`
Expected: "Loading N cores for 6s", then "Load ended", and no `yes` process left (`pgrep -x yes` prints nothing).

- [ ] **Step 2: OWNER, the run on battery**

Charger unplugged, Mac on a desk, nothing on top of it. The agent starts `tools/heat-load.sh 570` as a foreground command and tells the owner: **shut the lid now and leave it; open it when the message reaches your phone plus a minute, or after twelve minutes.** When the command ends the agent ends its turn, so the run ends as "finished".

Two outcomes are both results:

- The heat level stays at 0, or reaches 1 for less than 180 s: the run ends as `finished` after about ten minutes.
- The heat level stays at 1 or more for 180 s: the guard stops the run as `tooWarm`. That is the on-battery heat rule working, and it also repeats check B's beeps, message, sleep and summary without a special install.

- [ ] **Step 3: OWNER, the run on the charger**

Charger plugged in. Same command, same instruction.

- [ ] **Step 4: Record and decide**

From `/var/log/lid-awake.log`, copy every `heat a -> b` line of both runs with its time since the lid shut, and the battery percentage at both ends, into `docs/lid-test-results.md`. Then decide, and write the decision under the table:

| Seen | Decision |
|---|---|
| Level 0 throughout both runs | Keep the defaults. Say plainly that ten minutes on a desk did not reach level 1, so the heat rules are untested by real heat, and that a bag is warmer than a desk. |
| Level 1 on battery, stop after 180 s | Keep the defaults: the rule did what it is for. |
| Level 2 or 3 at any point | Keep the defaults; the immediate rule fired. Record how long it took. |
| Level 1 on the charger for the whole run, never 2 | Keep the defaults, and note that on the charger only level 2 and the two-hour limit stop a run. |

Update the README's heat sentence to say what was measured.

- [ ] **Step 5: Commit and push**

```bash
git add tools/heat-load.sh docs/lid-test-results.md README.md
git commit -m "Record the heat log" -m "Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push origin main
```

---

### Task 15: Whole-change review and close

- [ ] **Step 1: Review.** One fresh reviewer reads the spec, this plan and every commit of this plan (`git log --oneline db8e56e..HEAD`), runs `make test` and `tools/dry-run-together.sh`, and reports findings as critical, important or minor. It starts as soon as Task 12 is pushed and runs while the owner does Task 13, so she does not wait for it.
- [ ] **Step 2: Fix.** Every critical and important finding is fixed test-first, one commit each, pushed. If a fix changes the app binary, run `make install-app` again and ask the owner to use **Send a test message** once, because macOS asks for the Messages permission again after a rebuild. If a fix touches a path that Task 13 or 14 checked, repeat that check.
- [ ] **Step 3: Close.** `make test` passes; `git status` is clean; everything is pushed. Update the memory note `project_lid_awake.md`: what is installed, what was measured, which of the nine additions the owner has confirmed, what stays open.


---

## Changes made while executing

The code blocks above are the plan as written. Where they differ from the repository, the repository is right. What changed, in order:

- **Task 11, preferences.** The installed app logged that its own bundle identifier cannot be a defaults suite name. `Preferences` now uses the standard defaults for its own domain (`522a37c`).
- **Review, the message log.** The text Messages returns on a failure can contain the recipient. Only the error number goes to the log now: `MessageOutcome.logReason` (`0f35795`).
- **Review, external displays.** The menu says "Awake at a display: time and heat limits are off", and the app logs what macOS lists on every change: `Displays.describe`, `AppLoop`, `AppPolicy.menu` (`11db572`).
- **Review, tests and preferences.** Tests wrote files into `~/Library/Preferences`. They now use a store in memory: `PreferenceStore`, `MemoryStore` (`e4b5af5`).
- **Task 13 and 14, helper scripts.** `tools/app-lid-check.sh` was added (`54ed3aa`). The workers of `tools/heat-load.sh` stop by the clock, so a killed script cannot leave the cores loaded (`2ebda9c`).
- **Owner's decision, 23 Dec 2026: a hold never starts with the lid already shut.** Not in the plan. In real use the Mac woke for maintenance with the lid shut and was held awake by a session's new work. `AppPolicy.step` now starts a hold only on the guard's word that the lid is open, or that it is already holding; the status must be newer than the last silence between ticks (`statusNotBefore`, `sleepGap`); without a status nothing is asked; a refusal is logged once (`refused`). Seven older tests were changed with it, and `tools/dry-run-together.sh` now starts with the lid open, shuts it, and adds a session that begins with the lid shut (`7405147`).
- **Task 13.** Check B was run twice: the first time the lid was opened during the notice, which cancels the stop.
- **Task 14.** One run, on battery. The owner dropped the run on the charger.
