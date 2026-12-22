# lid-awake Guard Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build and install the root guard that owns the lid-sleep switch and enforces the safety stops, proven on the real lid with hand-written requests.

**Architecture:** A Swift package with a pure core library (`LidAwakeCore`: decision rules and file formats) and a small root executable (`lid-awake-guard`) that reads sensors and a request file every 5 seconds, calls the core, and sets the switch. The menu bar app is not in this plan; a shell script stands in for it.

**Tech Stack:** Swift 6.3 compiler in Swift 5 language mode, Swift Package Manager, Swift Testing, IOKit, `pmset`, `launchd`, Make. Command line tools only, no Xcode, no third-party packages.

**Spec:** `docs/superpowers/specs/2026-12-22-lid-awake-design.md`

**Scope:** This plan covers spec build steps 1 to 3 (lid test, core, guard) and the heat log. Build steps 4 to 7 (the app, summary, sounds, iMessage) get their own plan once this one is done, because they depend on what the lid test and the guard checks show.

**How the code in this plan was checked:** every Swift file and script below was compiled and run in a scratch folder on the target Mac before being pasted here. The full suite (83 tests) passed there, and a dry run of the guard read the real battery, lid and heat sensors. What has not been run is anything needing root or a closed lid: Tasks 1, 10 and 11.

## Global Constraints

- macOS 14 or later; developed and tested on macOS 27, Apple silicon.
- Swift tools version 6.0 with `swiftLanguageModes: [.v5]`.
- Build and test with the command line tools only. `make test` is the only supported way to run tests, because it passes the Swift Testing framework's location.
- No third-party dependencies. No prebuilt binaries.
- Limits (spec 3.2): battery floor 20%; heat level 2 or above stops at once; heat level 1 or above on battery for 180 s stops; time limit 7200 s per lid-shut run; request timeout 30 s; notice period 15 s; guard tick 5 s.
- Request file: `/var/run/lid-awake/request/hold`, one line, `v1 hold <count> [ext]` or `v1 release <finished|waiting|off> [ext]`, at most 128 bytes.
- Status file: `/var/run/lid-awake/status.json`. Log: `/var/log/lid-awake.log`, capped at 1 MB with one previous file.
- Launch label and installed name: `com.simonaoancea.lid-awake.guard`. Guard binary: `/Library/PrivilegedHelperTools/com.simonaoancea.lid-awake.guard`. Launch file: `/Library/LaunchDaemons/com.simonaoancea.lid-awake.guard.plist`.
- The installed guard never accepts simulated readings or a different folder; those need `--dry-run`.
- The guard never turns the switch on when it cannot read the battery, and treats an unreadable lid as shut.
- **Commits:** one commit per task, pushed to `origin main` in the same step. Every commit message ends with the line `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`.
- **OWNER steps:** steps marked **OWNER** need the owner's password or the owner's hands on the lid. The agent does not run `sudo`. The owner runs those commands in her own Terminal window and reports the output.
- License MIT. Do not add credits or references to other projects in code, README or commit messages unless the owner asks for them.

## Review Focus

Conditions the spec implies that are easy to miss. Each has a test in the task that owns the code.

1. **A request file dated in the future.** A dead app's request must not stay fresh for ever. Expected: counts as no request. Test: `aModificationTimeInTheFutureIsRefused` (Task 7).
2. **The Mac sleeps between two ticks for hours.** A notice period that outlived a sleep must still end. Expected: the guard stops and latches on the next tick. Test: `aNoticeThatOutlivedASleepStillEnds` (Task 3).
3. **The battery cannot be read.** Expected: the switch stays off. Test: `anUnreadableBatteryNeverTurnsTheSwitchOn` (Task 9).
4. **Something else changes the switch, or `pmset` fails once.** Expected: the guard puts the switch right on its next tick. Test: `aSwitchChangedBehindTheGuardsBackIsPutRight` (Task 9).
5. **The app dies at a desk with a monitor attached.** Expected: the switch goes off but the Mac is not put to sleep. Test: `theDisplayStateOutlivesASilentApp` (Task 9).

Also covered: a named pipe or symbolic link planted as the request file (Task 7), and a status file that cannot be written (Task 9).

---

## File Structure

```
Package.swift                                   package definition
Makefile                                        build, test, dry-run, install-guard, uninstall-guard
tools/lid-test.sh                               Task 1: measures what the lid does on this Mac
tools/guard-lid-check.sh                        Task 10: stands in for the app during lid checks
support/make-guard-plist.sh                     Task 10: writes the guard's launch file
docs/lid-test-results.md                        Tasks 1, 10, 11: what was measured
Sources/LidAwakeCore/Limits.swift               the safety limits and their defaults
Sources/LidAwakeCore/Model.swift                Request, Readings, GuardState, Action and friends
Sources/LidAwakeCore/GuardPolicy.swift          the decision rules, one pure function
Sources/LidAwakeCore/RequestLine.swift          the request line: parse and format
Sources/LidAwakeCore/StatusFile.swift           the status file: build, encode, decode
Sources/LidAwakeGuard/Arguments.swift           start-up arguments
Sources/LidAwakeGuard/RequestReader.swift       reads the request file as untrusted input
Sources/LidAwakeGuard/RunDirectory.swift        creates the shared folder with the right owners
Sources/LidAwakeGuard/GuardLog.swift            append-only log with a size cap
Sources/LidAwakeGuard/Sensors.swift             lid, battery, heat; real and fake
Sources/LidAwakeGuard/SleepSwitch.swift         the switch and "sleep now"; real and dry-run
Sources/LidAwakeGuard/GuardLoop.swift           one tick: read, decide, act, report
Sources/LidAwakeGuard/GuardMain.swift           wiring, timer, signals
Sources/LidAwakeGuard/main.swift                one line: GuardMain.run()
Tests/LidAwakeCoreTests/*.swift                 one test file per core source file
Tests/LidAwakeGuardTests/*.swift                one test file per guard source file, plus two helpers
```

---

### Task 1: Lid test by hand

Spec section 8, step 1. Nothing else is built until this passes.

**Files:**
- Create: `tools/lid-test.sh`
- Create: `docs/lid-test-results.md`

**Interfaces:**
- Consumes: nothing.
- Produces: `docs/lid-test-results.md`, which Tasks 10 and 11 append to.

- [ ] **Step 1: Write the script**

Create `tools/lid-test.sh`:

```bash
#!/bin/bash
# Lid test for lid-awake (spec section 8, step 1). Four runs, one per mode:
#
#   sudo tools/lid-test.sh baseline   switch untouched: does the lid sleep this Mac at all?
#   sudo tools/lid-test.sh hold       switch on the whole time: does the Mac stay awake?
#   sudo tools/lid-test.sh release    switch turned off 30 s after the lid shuts: does the Mac sleep by itself?
#   sudo tools/lid-test.sh sleepnow   as release, followed by "pmset sleepnow"
#
# For each run: start it, shut the lid, wait two minutes, open the lid, read the verdict.
# It holds an idle-sleep assertion like the one Claude Code holds while working,
# always turns the switch off when it ends, and gives up after ten minutes.
set -u

MODE="${1:-}"
case "$MODE" in
  baseline|hold|release|sleepnow) ;;
  *) echo "usage: sudo $0 baseline|hold|release|sleepnow" >&2; exit 64 ;;
esac

DRY="${LID_TEST_DRY:-0}"      # 1 = leave the switch alone, to check the script itself
MAX="${LID_TEST_MAX:-600}"    # give up after this many seconds
RELEASE_AFTER=30              # release and sleepnow act this long after the lid shuts

if [ "$DRY" != 1 ] && [ "$(id -u)" != 0 ]; then
  echo "Run this with sudo: it changes a system power setting." >&2
  exit 77
fi

LOG="$(mktemp -t "lid-test-$MODE")"
chmod 644 "$LOG"

pm() {
  if [ "$DRY" = 1 ]; then echo "(dry) pmset $*"; else /usr/bin/pmset "$@" >/dev/null; fi
}
lid_is_shut() {
  /usr/sbin/ioreg -r -k AppleClamshellState -d 1 | grep -q '"AppleClamshellState" = Yes'
}

/usr/bin/caffeinate -i -t "$MAX" &
CAFFEINATE=$!
cleanup() {
  kill "$CAFFEINATE" 2>/dev/null
  [ "$MODE" = baseline ] || pm -a disablesleep 0
}
trap cleanup EXIT
trap 'exit 130' INT TERM

if [ "$MODE" = baseline ]; then
  echo "Switch untouched. Shut the lid now, wait two minutes, then open it."
else
  pm -a disablesleep 1
  echo "Switch is on. Shut the lid now, wait two minutes, then open it."
fi

start=$(date +%s)
shut_at=""
released_at=""
opened_at=""
while :; do
  now=$(date +%s)
  if lid_is_shut; then lid=shut; else lid=open; fi
  echo "$now $lid" >> "$LOG"
  if [ "$lid" = shut ] && [ -z "$shut_at" ]; then shut_at=$now; fi
  if [ -n "$shut_at" ] && [ "$lid" = open ]; then opened_at=$now; break; fi
  if { [ "$MODE" = release ] || [ "$MODE" = sleepnow ]; } && [ -n "$shut_at" ] && [ -z "$released_at" ] \
     && [ $((now - shut_at)) -ge "$RELEASE_AFTER" ]; then
    released_at=$now
    echo "$now released" >> "$LOG"
    pm -a disablesleep 0
    if [ "$MODE" = sleepnow ]; then pm sleepnow; fi
  fi
  if [ $((now - start)) -ge "$MAX" ]; then break; fi
  sleep 1
done

echo
if [ -z "$shut_at" ]; then
  echo "NOTHING MEASURED: the lid was never shut."
  echo "Log: $LOG"
  exit 1
fi
if [ -z "$opened_at" ]; then
  echo "Gave up after ${MAX}s with the lid still shut."
fi

# The longest silence between two log lines is how long the Mac was asleep.
read -r gap gap_start <<<"$(awk '$2 != "released" { if (seen && $1 - prev > max) { max = $1 - prev; at = prev } prev = $1; seen = 1 }
                               END { print max + 0, at + 0 }' "$LOG")"
echo "Lid shut for $(( ${opened_at:-$now} - shut_at ))s. Longest silence in the log: ${gap}s."

case "$MODE" in
  baseline)
    if [ "$gap" -gt 10 ]; then
      echo "AS EXPECTED: without the switch, this Mac sleeps when the lid shuts."
    else
      echo "SURPRISE: without the switch, this Mac stayed awake with the lid shut."
    fi ;;
  hold)
    if [ "$gap" -le 3 ]; then
      echo "PASS: the switch kept this Mac awake with the lid shut."
    else
      echo "FAIL: the Mac slept for ${gap}s although the switch was on."
    fi ;;
  release|sleepnow)
    if [ -z "$released_at" ]; then
      echo "INCONCLUSIVE: the lid was opened before the ${RELEASE_AFTER}s mark. Run it again and wait longer."
    elif [ "$gap" -gt 10 ] && [ "$gap_start" -lt "$released_at" ]; then
      echo "FAIL: the Mac slept before the switch was turned off."
    elif [ "$gap" -gt 10 ]; then
      echo "PASS: the Mac slept $((gap_start - released_at))s after the switch was turned off."
    else
      echo "NO SLEEP: the Mac stayed awake after the switch was turned off."
    fi ;;
esac
echo "Log: $LOG"
```

Then make it executable:

```bash
chmod +x tools/lid-test.sh
```

- [ ] **Step 2: Check the script itself, without touching the switch**

Run: `LID_TEST_DRY=1 LID_TEST_MAX=4 tools/lid-test.sh hold; echo "exit=$?"`

Expected (the log path differs):

```
(dry) pmset -a disablesleep 1
Switch is on. Shut the lid now, wait two minutes, then open it.

NOTHING MEASURED: the lid was never shut.
Log: /var/folders/.../lid-test-hold.XXXXXXXXXX
(dry) pmset -a disablesleep 0
exit=1
```

Run: `tools/lid-test.sh hold; echo "exit=$?"`
Expected: `Run this with sudo: it changes a system power setting.` and `exit=77`.

- [ ] **Step 3: Commit and push**

```bash
git add tools/lid-test.sh
git commit -m "Add lid test script

Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push
```

- [ ] **Step 4: OWNER runs the four measurements**

On battery, with no external display attached. In her own Terminal window, one after the other. For each: start it, shut the lid, wait two minutes, open the lid, copy the lines printed after the blank line.

```bash
cd ~/Projects/lid-awake
sudo tools/lid-test.sh baseline
sudo tools/lid-test.sh hold
sudo tools/lid-test.sh release
sudo tools/lid-test.sh sleepnow
```

- [ ] **Step 5: Record the results**

Create `docs/lid-test-results.md` with this content, replacing each quoted line with the two lines the script printed for that run (the "Lid shut for …" line and the verdict line):

```markdown
# Lid test results

Measured on the target Mac, on battery, no external display.

## Task 1: what the lid does

| Run | Printed by `tools/lid-test.sh` |
|---|---|
| baseline | "Lid shut for …" / verdict |
| hold | "Lid shut for …" / verdict |
| release | "Lid shut for …" / verdict |
| sleepnow | "Lid shut for …" / verdict |
```

- [ ] **Step 6: Decide whether to go on**

Apply these rules to the four verdict lines, in order:

| Verdict | Action |
|---|---|
| `hold` prints `FAIL` | **Stop.** The switch does not hold this Mac awake. Report to the owner; no further task runs. |
| `baseline` prints `SURPRISE` | **Stop.** The Mac stays awake without the switch. Report to the owner; the tool's purpose has to be rethought. |
| `release` and `sleepnow` both print `NO SLEEP` | **Stop.** Nothing the guard can do puts the Mac to sleep with the lid shut. Report to the owner. |
| `release` or `sleepnow` prints `FAIL` | **Stop.** The switch released early. Report to the owner. |
| Any run prints `INCONCLUSIVE` or `NOTHING MEASURED` | Ask the owner to repeat that run. |
| `hold` prints `PASS`, `baseline` prints `AS EXPECTED`, and `release` or `sleepnow` prints `PASS` | Go on to Task 2. |

Add one line under the table in `docs/lid-test-results.md` saying which rule applied, in these words: `Decision: go on.` or `Decision: stopped, because <the verdict that stopped it>.`

- [ ] **Step 7: Commit and push**

```bash
git add docs/lid-test-results.md
git commit -m "Record lid test results

Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push
```

---

### Task 2: Package, test command and model

**Files:**
- Create: `Package.swift`
- Create: `Makefile`
- Create: `Sources/LidAwakeCore/Limits.swift`
- Create: `Sources/LidAwakeCore/Model.swift`
- Test: `Tests/LidAwakeCoreTests/ModelTests.swift`

**Interfaces:**
- Consumes: nothing.
- Produces:
  - `struct Limits` with `batteryFloorPercent: Int`, `heatImmediateLevel: Int`, `heatOnBatteryLevel: Int`, `heatOnBatteryWindow: TimeInterval`, `timeLimit: TimeInterval`, `requestTimeout: TimeInterval`, `noticePeriod: TimeInterval`, and `init()`.
  - `enum ReleaseReason: String` — `finished`, `waiting`, `off`.
  - `enum Request` — `.hold(count: Int, externalDisplay: Bool)`, `.release(reason: ReleaseReason, externalDisplay: Bool)`, `.none`; `var externalDisplay: Bool?`.
  - `struct Readings` — `request`, `lidClosed`, `externalDisplay`, `onCharger`, `batteryPercent`, `heatLevel`; `var lidShut: Bool`.
  - `enum Phase: String` — `idle`, `holding`, `notice`, `stopped`.
  - `enum StopReason: String` — `finished`, `waiting`, `off`, `tooWarm`, `batteryLow`, `timeLimit`, `toolProblem`, `lidOpened`.
  - `struct RunRecord` — `lidShutAt`, `endedAt`, `reason`, `batteryAtShut`, `batteryAtEnd`.
  - `struct GuardState` — `phase`, `reason`, `lidShutSince`, `batteryAtShut`, `heatSince`, `noticeEndsAt`, `lastRun`; `var switchOn: Bool`.
  - `enum Action` — `switchOn`, `switchOff`, `sleepNow`.
  - `make test` and `make build`.

- [ ] **Step 1: Write the package file, the Makefile and the failing test**

Create `Package.swift`:

```swift
// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "lid-awake",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "LidAwakeCore"),
        .testTarget(name: "LidAwakeCoreTests", dependencies: ["LidAwakeCore"]),
    ],
    swiftLanguageModes: [.v5]
)
```

Create `Makefile` (recipe lines start with a tab):

```make
# Swift Testing ships with the command line tools but is not on their default
# search path, so the test build names its location explicitly.
CLT := /Library/Developer/CommandLineTools
ifneq ($(wildcard $(CLT)/Library/Developer/Frameworks/Testing.framework),)
TEST_FLAGS := \
	-Xswiftc -F -Xswiftc $(CLT)/Library/Developer/Frameworks \
	-Xswiftc -plugin-path -Xswiftc $(CLT)/usr/lib/swift/host/plugins/testing \
	-Xlinker -F -Xlinker $(CLT)/Library/Developer/Frameworks \
	-Xlinker -rpath -Xlinker $(CLT)/Library/Developer/Frameworks \
	-Xlinker -rpath -Xlinker $(CLT)/Library/Developer/usr/lib
endif

.PHONY: build test

build:
	swift build -c release

test:
	swift test $(TEST_FLAGS)
```

Create `Tests/LidAwakeCoreTests/ModelTests.swift`:

```swift
import Foundation
import Testing
@testable import LidAwakeCore

@Test func limitsDefaultToTheSpecValues() {
    let limits = Limits()
    #expect(limits.batteryFloorPercent == 20)
    #expect(limits.heatImmediateLevel == 2)
    #expect(limits.heatOnBatteryLevel == 1)
    #expect(limits.heatOnBatteryWindow == 180)
    #expect(limits.timeLimit == 7200)
    #expect(limits.requestTimeout == 30)
    #expect(limits.noticePeriod == 15)
}

@Test func lidCountsAsShutOnlyWithoutAnExternalDisplay() {
    var readings = Readings(request: .none, lidClosed: true, externalDisplay: false,
                            onCharger: false, batteryPercent: 80, heatLevel: 0)
    #expect(readings.lidShut)
    readings.externalDisplay = true
    #expect(!readings.lidShut)
    readings.lidClosed = false
    #expect(!readings.lidShut)
}

@Test func switchIsOnWhileHoldingAndDuringTheNotice() {
    var state = GuardState()
    #expect(!state.switchOn)
    state.phase = .holding
    #expect(state.switchOn)
    state.phase = .notice
    #expect(state.switchOn)
    state.phase = .stopped
    #expect(!state.switchOn)
}

@Test func requestCarriesTheDisplayStateOnlyWhenThereIsARequest() {
    #expect(Request.hold(count: 1, externalDisplay: true).externalDisplay == true)
    #expect(Request.release(reason: .finished, externalDisplay: false).externalDisplay == false)
    #expect(Request.none.externalDisplay == nil)
}
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `make test`
Expected: FAIL to compile with `no such module 'LidAwakeCore'`.

- [ ] **Step 3: Write the model**

Create `Sources/LidAwakeCore/Limits.swift`:

```swift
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

    public init() {}
}
```

Create `Sources/LidAwakeCore/Model.swift`:

```swift
import Foundation

/// Why the app released its request. Spec 3.3, the reasons decided by the app.
public enum ReleaseReason: String, Codable, Sendable, CaseIterable {
    case finished, waiting, off
}

/// What the app is asking for, as read from the request file. Spec 4.4.
public enum Request: Equatable, Sendable {
    case hold(count: Int, externalDisplay: Bool)
    case release(reason: ReleaseReason, externalDisplay: Bool)
    /// No request file, or one that is stale, unreadable or unparsable.
    case none

    /// The display state the app reported, when there is a request to carry it.
    public var externalDisplay: Bool? {
        switch self {
        case .hold(_, let externalDisplay), .release(_, let externalDisplay): return externalDisplay
        case .none: return nil
        }
    }
}

/// Everything the guard reads on one tick.
public struct Readings: Equatable, Sendable {
    public var request: Request
    public var lidClosed: Bool
    public var externalDisplay: Bool
    public var onCharger: Bool
    public var batteryPercent: Int
    /// macOS heat level: 0 nominal, 1 fair, 2 serious, 3 critical.
    public var heatLevel: Int

    public init(request: Request, lidClosed: Bool, externalDisplay: Bool,
                onCharger: Bool, batteryPercent: Int, heatLevel: Int) {
        self.request = request
        self.lidClosed = lidClosed
        self.externalDisplay = externalDisplay
        self.onCharger = onCharger
        self.batteryPercent = batteryPercent
        self.heatLevel = heatLevel
    }

    /// Spec 3.2: while an external display is in use the guard treats the lid as open.
    public var lidShut: Bool { lidClosed && !externalDisplay }
}

public enum Phase: String, Codable, Sendable {
    case idle, holding, notice, stopped
}

/// Why a lid-shut run ended, or why the switch is being kept off. Spec 3.3.
public enum StopReason: String, Codable, Sendable {
    case finished, waiting, off
    case tooWarm, batteryLow, timeLimit, toolProblem, lidOpened
}

/// One finished lid-shut run, kept for the lid-open summary.
public struct RunRecord: Codable, Equatable, Sendable {
    public var lidShutAt: Date
    public var endedAt: Date
    public var reason: StopReason
    public var batteryAtShut: Int
    public var batteryAtEnd: Int

    public init(lidShutAt: Date, endedAt: Date, reason: StopReason, batteryAtShut: Int, batteryAtEnd: Int) {
        self.lidShutAt = lidShutAt
        self.endedAt = endedAt
        self.reason = reason
        self.batteryAtShut = batteryAtShut
        self.batteryAtEnd = batteryAtEnd
    }
}

/// What the guard remembers between ticks.
public struct GuardState: Equatable, Sendable {
    public var phase: Phase = .idle
    /// In `notice` and `stopped`: the safety stop that fired. In `idle`: set
    /// only when the battery rule is what keeps the switch off.
    public var reason: StopReason? = nil
    /// When the lid was first seen shut. Nil while the lid is open.
    public var lidShutSince: Date? = nil
    public var batteryAtShut: Int? = nil
    /// Start of the current unbroken on-battery heat window.
    public var heatSince: Date? = nil
    public var noticeEndsAt: Date? = nil
    public var lastRun: RunRecord? = nil

    public init() {}

    public var switchOn: Bool { phase == .holding || phase == .notice }
}

public enum Action: Equatable, Sendable {
    case switchOn, switchOff, sleepNow
}
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `make test`
Expected: PASS, ending with `Test run with 4 tests in 0 suites passed`.

- [ ] **Step 5: Commit and push**

```bash
git add Package.swift Makefile Sources/LidAwakeCore Tests/LidAwakeCoreTests
git commit -m "Add package, test command and core model

Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push
```

---

### Task 3: Guard policy

The decision rules of spec 3.1 to 3.3 and 4.2 as one pure function.

**Files:**
- Create: `Sources/LidAwakeCore/GuardPolicy.swift`
- Test: `Tests/LidAwakeCoreTests/GuardPolicyTests.swift`

**Interfaces:**
- Consumes: `GuardState`, `Readings`, `Request`, `Limits`, `Action`, `StopReason`, `RunRecord` from Task 2.
- Produces: `GuardPolicy.step(_ state: GuardState, _ readings: Readings, now: Date, limits: Limits = Limits()) -> (state: GuardState, actions: [Action])`.

Rules the function implements, for the reader of the tests:

- The lid counts as shut only without an external display (`readings.lidShut`).
- `idle` + hold request → `holding`, unless on battery at or below the floor, which keeps it `idle` with reason `batteryLow`.
- `holding` + release or no request → `idle`, switch off, and "sleep now" if the lid is shut.
- `holding` + lid shut + a safety stop → `notice` for 15 s with the switch still on.
- `notice` + time up → `stopped`, switch off, "sleep now". `stopped` lasts until the lid opens.
- Opening the lid cancels a notice, clears the latch and ends the run clock.
- A run that ends with the lid shut, or by the lid opening while holding, is written to `lastRun`.

- [ ] **Step 1: Write the failing tests**

Create `Tests/LidAwakeCoreTests/GuardPolicyTests.swift`:

```swift
import Foundation
import Testing
@testable import LidAwakeCore

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
private let hold = Request.hold(count: 1, externalDisplay: false)

private func readings(_ request: Request = hold, lidClosed: Bool = false, externalDisplay: Bool = false,
                      onCharger: Bool = false, battery: Int = 80, heat: Int = 0) -> Readings {
    Readings(request: request, lidClosed: lidClosed, externalDisplay: externalDisplay,
             onCharger: onCharger, batteryPercent: battery, heatLevel: heat)
}

/// A guard that is already holding. With `lidShutFor`, the lid closed that many seconds before `t0`.
private func holding(lidShutFor seconds: TimeInterval? = nil, batteryAtShut: Int = 80) -> GuardState {
    var state = GuardState()
    state.phase = .holding
    if let seconds {
        state.lidShutSince = t0.addingTimeInterval(-seconds)
        state.batteryAtShut = batteryAtShut
    }
    return state
}

// MARK: Turning the switch on

@Test func aHoldRequestTurnsTheSwitchOn() {
    let (state, actions) = GuardPolicy.step(GuardState(), readings(), now: t0)
    #expect(state.phase == .holding)
    #expect(actions == [.switchOn])
}

@Test func withoutARequestNothingHappens() {
    let (state, actions) = GuardPolicy.step(GuardState(), readings(.none), now: t0)
    #expect(state.phase == .idle)
    #expect(state.reason == nil)
    #expect(actions.isEmpty)
}

@Test func aReleaseWhileIdleDoesNothing() {
    let (state, actions) = GuardPolicy.step(GuardState(), readings(.release(reason: .finished, externalDisplay: false)), now: t0)
    #expect(state.phase == .idle)
    #expect(actions.isEmpty)
}

@Test func lowBatteryBlocksTheSwitchAndSaysWhy() {
    let (state, actions) = GuardPolicy.step(GuardState(), readings(battery: 20), now: t0)
    #expect(state.phase == .idle)
    #expect(state.reason == .batteryLow)
    #expect(actions.isEmpty)
}

@Test func lowBatteryDoesNotBlockOnTheCharger() {
    let (state, actions) = GuardPolicy.step(GuardState(), readings(onCharger: true, battery: 5), now: t0)
    #expect(state.phase == .holding)
    #expect(actions == [.switchOn])
}

@Test func batteryJustAboveTheFloorIsAllowed() {
    let (state, _) = GuardPolicy.step(GuardState(), readings(battery: 21), now: t0)
    #expect(state.phase == .holding)
}

@Test func holdingWithTheLidOpenChangesNothing() {
    let (state, actions) = GuardPolicy.step(holding(), readings(heat: 3), now: t0)
    #expect(state.phase == .holding)
    #expect(actions.isEmpty)
}

// MARK: Normal endings

@Test func aReleaseWithTheLidOpenOnlyTurnsTheSwitchOff() {
    let (state, actions) = GuardPolicy.step(holding(), readings(.release(reason: .finished, externalDisplay: false)), now: t0)
    #expect(state.phase == .idle)
    #expect(actions == [.switchOff])
    #expect(state.lastRun == nil)
}

@Test func aReleaseWithTheLidShutSleepsTheMacAndRecordsTheRun() {
    let request = Request.release(reason: .waiting, externalDisplay: false)
    let (state, actions) = GuardPolicy.step(holding(lidShutFor: 600, batteryAtShut: 78),
                                            readings(request, lidClosed: true, battery: 71), now: t0)
    #expect(state.phase == .idle)
    #expect(actions == [.switchOff, .sleepNow])
    #expect(state.lastRun == RunRecord(lidShutAt: t0.addingTimeInterval(-600), endedAt: t0, reason: .waiting,
                                       batteryAtShut: 78, batteryAtEnd: 71))
}

@Test func eachReleaseReasonIsRecordedAsItself() {
    for (release, expected) in [(ReleaseReason.finished, StopReason.finished), (.waiting, .waiting), (.off, .off)] {
        let (state, _) = GuardPolicy.step(holding(lidShutFor: 60),
                                          readings(.release(reason: release, externalDisplay: false), lidClosed: true), now: t0)
        #expect(state.lastRun?.reason == expected)
    }
}

@Test func aSilentAppWithTheLidShutIsAToolProblem() {
    let (state, actions) = GuardPolicy.step(holding(lidShutFor: 60), readings(.none, lidClosed: true), now: t0)
    #expect(state.phase == .idle)
    #expect(actions == [.switchOff, .sleepNow])
    #expect(state.lastRun?.reason == .toolProblem)
}

@Test func aSilentAppWithTheLidOpenOnlyTurnsTheSwitchOff() {
    let (state, actions) = GuardPolicy.step(holding(), readings(.none), now: t0)
    #expect(state.phase == .idle)
    #expect(actions == [.switchOff])
    #expect(state.lastRun == nil)
}

// MARK: The lid

@Test func closingTheLidStartsTheRunClock() {
    let (state, actions) = GuardPolicy.step(holding(), readings(lidClosed: true, battery: 64), now: t0)
    #expect(state.phase == .holding)
    #expect(state.lidShutSince == t0)
    #expect(state.batteryAtShut == 64)
    #expect(actions.isEmpty)
}

@Test func theRunClockKeepsItsStartOnLaterTicks() {
    let (state, _) = GuardPolicy.step(holding(lidShutFor: 300), readings(lidClosed: true), now: t0)
    #expect(state.lidShutSince == t0.addingTimeInterval(-300))
}

@Test func openingTheLidWhileHoldingEndsTheRunAndKeepsHolding() {
    let (state, actions) = GuardPolicy.step(holding(lidShutFor: 300, batteryAtShut: 90), readings(battery: 88), now: t0)
    #expect(state.phase == .holding)
    #expect(actions.isEmpty)
    #expect(state.lidShutSince == nil)
    #expect(state.lastRun == RunRecord(lidShutAt: t0.addingTimeInterval(-300), endedAt: t0, reason: .lidOpened,
                                       batteryAtShut: 90, batteryAtEnd: 88))
}

// MARK: Safety stops

@Test func lowBatteryWithTheLidShutStartsTheNotice() {
    let (state, actions) = GuardPolicy.step(holding(lidShutFor: 60), readings(lidClosed: true, battery: 20), now: t0)
    #expect(state.phase == .notice)
    #expect(state.reason == .batteryLow)
    #expect(state.noticeEndsAt == t0.addingTimeInterval(15))
    #expect(actions.isEmpty)
    #expect(state.switchOn)
}

@Test func lowBatteryWithTheLidOpenTurnsTheSwitchOffWithoutALatch() {
    let (state, actions) = GuardPolicy.step(holding(), readings(battery: 19), now: t0)
    #expect(state.phase == .idle)
    #expect(state.reason == .batteryLow)
    #expect(actions == [.switchOff])
}

@Test func seriousHeatStopsAtOnceOnTheCharger() {
    let (state, _) = GuardPolicy.step(holding(lidShutFor: 60), readings(lidClosed: true, onCharger: true, heat: 2), now: t0)
    #expect(state.phase == .notice)
    #expect(state.reason == .tooWarm)
}

@Test func seriousHeatStopsAtOnceOnBattery() {
    let (state, _) = GuardPolicy.step(holding(lidShutFor: 60), readings(lidClosed: true, heat: 3), now: t0)
    #expect(state.phase == .notice)
    #expect(state.reason == .tooWarm)
}

@Test func fairHeatOnBatteryStopsOnlyAfterTheWindow() {
    var state = holding(lidShutFor: 60)
    (state, _) = GuardPolicy.step(state, readings(lidClosed: true, heat: 1), now: t0)
    #expect(state.phase == .holding)
    #expect(state.heatSince == t0)
    (state, _) = GuardPolicy.step(state, readings(lidClosed: true, heat: 1), now: t0.addingTimeInterval(179))
    #expect(state.phase == .holding)
    (state, _) = GuardPolicy.step(state, readings(lidClosed: true, heat: 1), now: t0.addingTimeInterval(180))
    #expect(state.phase == .notice)
    #expect(state.reason == .tooWarm)
}

@Test func aCoolTickRestartsTheHeatWindow() {
    var state = holding(lidShutFor: 60)
    (state, _) = GuardPolicy.step(state, readings(lidClosed: true, heat: 1), now: t0)
    (state, _) = GuardPolicy.step(state, readings(lidClosed: true, heat: 0), now: t0.addingTimeInterval(100))
    #expect(state.heatSince == nil)
    (state, _) = GuardPolicy.step(state, readings(lidClosed: true, heat: 1), now: t0.addingTimeInterval(105))
    (state, _) = GuardPolicy.step(state, readings(lidClosed: true, heat: 1), now: t0.addingTimeInterval(200))
    #expect(state.phase == .holding)
}

@Test func fairHeatOnTheChargerNeverStops() {
    var state = holding(lidShutFor: 60)
    (state, _) = GuardPolicy.step(state, readings(lidClosed: true, onCharger: true, heat: 1), now: t0)
    (state, _) = GuardPolicy.step(state, readings(lidClosed: true, onCharger: true, heat: 1), now: t0.addingTimeInterval(3000))
    #expect(state.phase == .holding)
    #expect(state.heatSince == nil)
}

@Test func theHeatWindowStartsNoEarlierThanTheLidClosing() {
    var state = holding()
    (state, _) = GuardPolicy.step(state, readings(heat: 1), now: t0)
    #expect(state.heatSince == nil)
    (state, _) = GuardPolicy.step(state, readings(lidClosed: true, heat: 1), now: t0.addingTimeInterval(600))
    #expect(state.heatSince == t0.addingTimeInterval(600))
    #expect(state.phase == .holding)
}

@Test func theTimeLimitStopsALongRun() {
    var (state, _) = GuardPolicy.step(holding(lidShutFor: 7199), readings(lidClosed: true), now: t0)
    #expect(state.phase == .holding)
    (state, _) = GuardPolicy.step(holding(lidShutFor: 7200), readings(lidClosed: true), now: t0)
    #expect(state.phase == .notice)
    #expect(state.reason == .timeLimit)
}

@Test func theTimeLimitAppliesOnTheChargerToo() {
    let (state, _) = GuardPolicy.step(holding(lidShutFor: 7200), readings(lidClosed: true, onCharger: true), now: t0)
    #expect(state.reason == .timeLimit)
}

@Test func customLimitsAreHonoured() {
    var limits = Limits()
    limits.timeLimit = 120
    limits.batteryFloorPercent = 50
    let (timed, _) = GuardPolicy.step(holding(lidShutFor: 120), readings(lidClosed: true), now: t0, limits: limits)
    #expect(timed.reason == .timeLimit)
    let (blocked, _) = GuardPolicy.step(GuardState(), readings(battery: 50), now: t0, limits: limits)
    #expect(blocked.reason == .batteryLow)
}

// MARK: Notice and latch

private func inNotice(_ reason: StopReason = .tooWarm) -> GuardState {
    var state = holding(lidShutFor: 600, batteryAtShut: 80)
    state.phase = .notice
    state.reason = reason
    state.noticeEndsAt = t0.addingTimeInterval(15)
    return state
}

@Test func duringTheNoticeTheSwitchStaysOn() {
    let (state, actions) = GuardPolicy.step(inNotice(), readings(lidClosed: true), now: t0.addingTimeInterval(14))
    #expect(state.phase == .notice)
    #expect(actions.isEmpty)
}

@Test func afterTheNoticeTheMacSleepsAndTheGuardLatches() {
    let (state, actions) = GuardPolicy.step(inNotice(.batteryLow), readings(lidClosed: true, battery: 19), now: t0.addingTimeInterval(15))
    #expect(state.phase == .stopped)
    #expect(state.reason == .batteryLow)
    #expect(actions == [.switchOff, .sleepNow])
    #expect(state.lastRun?.reason == .batteryLow)
    #expect(state.lastRun?.batteryAtShut == 80)
    #expect(state.lastRun?.batteryAtEnd == 19)
}

@Test func aNoticeThatOutlivedASleepStillEnds() {
    // The Mac can be asleep for hours between two ticks.
    let (state, actions) = GuardPolicy.step(inNotice(), readings(lidClosed: true), now: t0.addingTimeInterval(20_000))
    #expect(state.phase == .stopped)
    #expect(actions == [.switchOff, .sleepNow])
}

@Test func theNoticeEndsEvenIfTheAppGoesSilent() {
    let (state, actions) = GuardPolicy.step(inNotice(), readings(.none, lidClosed: true), now: t0.addingTimeInterval(15))
    #expect(state.phase == .stopped)
    #expect(actions == [.switchOff, .sleepNow])
}

@Test func openingTheLidCancelsTheNotice() {
    let (state, actions) = GuardPolicy.step(inNotice(), readings(), now: t0.addingTimeInterval(5))
    #expect(state.phase == .holding)
    #expect(state.reason == nil)
    #expect(state.noticeEndsAt == nil)
    #expect(actions.isEmpty)
    #expect(state.lastRun?.reason == .lidOpened)
}

private func stopped(_ reason: StopReason = .tooWarm) -> GuardState {
    var state = GuardState()
    state.phase = .stopped
    state.reason = reason
    state.lidShutSince = t0.addingTimeInterval(-600)
    state.batteryAtShut = 80
    return state
}

@Test func aStoppedGuardStaysStoppedWhileTheLidIsShut() {
    let (state, actions) = GuardPolicy.step(stopped(.batteryLow), readings(lidClosed: true, onCharger: true, battery: 100), now: t0)
    #expect(state.phase == .stopped)
    #expect(state.reason == .batteryLow)
    #expect(actions.isEmpty)
}

@Test func openingTheLidClearsTheLatchAndHoldsAgainAtOnce() {
    let (state, actions) = GuardPolicy.step(stopped(), readings(), now: t0)
    #expect(state.phase == .holding)
    #expect(state.reason == nil)
    #expect(actions == [.switchOn])
}

@Test func openingTheLidWithNoRequestReturnsToIdle() {
    let (state, actions) = GuardPolicy.step(stopped(), readings(.none), now: t0)
    #expect(state.phase == .idle)
    #expect(state.reason == nil)
    #expect(actions.isEmpty)
}

// MARK: External display

@Test func withAnExternalDisplayTheLidShutRulesDoNotApply() {
    let (state, actions) = GuardPolicy.step(holding(),
                                            readings(.hold(count: 1, externalDisplay: true), lidClosed: true, externalDisplay: true, heat: 3),
                                            now: t0)
    #expect(state.phase == .holding)
    #expect(state.lidShutSince == nil)
    #expect(actions.isEmpty)
}

@Test func withAnExternalDisplayAReleaseNeverSleepsTheMac() {
    let (state, actions) = GuardPolicy.step(holding(),
                                            readings(.release(reason: .finished, externalDisplay: true), lidClosed: true, externalDisplay: true),
                                            now: t0)
    #expect(state.phase == .idle)
    #expect(actions == [.switchOff])
    #expect(state.lastRun == nil)
}

// MARK: Odd clocks

@Test func aClockThatJumpsBackwardsDoesNotStopOrCrash() {
    var state = holding()
    state.lidShutSince = t0.addingTimeInterval(3600)
    state.batteryAtShut = 80
    let (next, actions) = GuardPolicy.step(state, readings(lidClosed: true), now: t0)
    #expect(next.phase == .holding)
    #expect(actions.isEmpty)
}
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `make test`
Expected: FAIL to compile with `cannot find 'GuardPolicy' in scope`.

- [ ] **Step 3: Write the policy**

Create `Sources/LidAwakeCore/GuardPolicy.swift`:

```swift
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
            if readings.lidShut { actions.append(.sleepNow) }
        }
        func safetyStop() -> StopReason? {
            if readings.heatLevel >= limits.heatImmediateLevel { return .tooWarm }
            if let since = next.heatSince, now.timeIntervalSince(since) >= limits.heatOnBatteryWindow { return .tooWarm }
            if let since = next.lidShutSince, now.timeIntervalSince(since) >= limits.timeLimit { return .timeLimit }
            return nil
        }

        // 1. Lid. Opening the lid ends latches and every lid-shut timer.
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
                actions.append(.switchOff)
                actions.append(.sleepNow)
            }

        case .stopped:
            break
        }

        return (next, actions)
    }
}
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `make test`
Expected: PASS, ending with `Test run with 41 tests in 0 suites passed`.

- [ ] **Step 5: Commit and push**

```bash
git add Sources/LidAwakeCore/GuardPolicy.swift Tests/LidAwakeCoreTests/GuardPolicyTests.swift
git commit -m "Add guard policy

Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push
```

---

### Task 4: Request line

**Files:**
- Create: `Sources/LidAwakeCore/RequestLine.swift`
- Test: `Tests/LidAwakeCoreTests/RequestLineTests.swift`

**Interfaces:**
- Consumes: `Request`, `ReleaseReason` from Task 2.
- Produces: `RequestLine.maxBytes: Int` (128), `RequestLine.parse(_ text: String) -> Request`, `RequestLine.format(_ request: Request) -> String?`.

- [ ] **Step 1: Write the failing tests**

Create `Tests/LidAwakeCoreTests/RequestLineTests.swift`:

```swift
import Foundation
import Testing
@testable import LidAwakeCore

@Test func parsesAHold() {
    #expect(RequestLine.parse("v1 hold 2") == .hold(count: 2, externalDisplay: false))
    #expect(RequestLine.parse("v1 hold 2 ext") == .hold(count: 2, externalDisplay: true))
}

@Test func parsesEveryRelease() {
    for reason in ReleaseReason.allCases {
        #expect(RequestLine.parse("v1 release \(reason.rawValue)") == .release(reason: reason, externalDisplay: false))
        #expect(RequestLine.parse("v1 release \(reason.rawValue) ext") == .release(reason: reason, externalDisplay: true))
    }
}

@Test func ignoresSurroundingWhitespace() {
    #expect(RequestLine.parse("v1 hold 1\n") == .hold(count: 1, externalDisplay: false))
    #expect(RequestLine.parse("  v1 hold 1  \r\n") == .hold(count: 1, externalDisplay: false))
}

@Test(arguments: [
    "", " ", "\n", "hold 1", "v2 hold 1", "v1", "v1 hold", "v1 hold 0", "v1 hold -1", "v1 hold 1000",
    "v1 hold 01", "v1 hold +1", "v1 hold one", "v1 hold 1.0", "v1  hold 1", "v1 hold  1",
    "v1 hold 1 extra", "v1 hold 1 ext ext", "v1 hold 1 EXT", "V1 hold 1", "v1 HOLD 1",
    "v1 release", "v1 release done", "v1 release finished now", "v1 sleep 1",
    "v1 hold 1\nv1 hold 2", "\u{0}\u{1}\u{2}",
])
func rejectsAnythingElse(_ text: String) {
    #expect(RequestLine.parse(text) == .none)
}

@Test func formatsWhatItParses() {
    let requests: [Request] = [
        .hold(count: 1, externalDisplay: false), .hold(count: 12, externalDisplay: true),
        .release(reason: .finished, externalDisplay: false), .release(reason: .off, externalDisplay: true),
    ]
    for request in requests {
        let line = RequestLine.format(request)
        #expect(line != nil)
        #expect(RequestLine.parse(line ?? "") == request)
    }
    #expect(RequestLine.format(.none) == nil)
}

@Test func everyLineFitsTheReadLimit() {
    let longest = RequestLine.format(.release(reason: .finished, externalDisplay: true)) ?? ""
    #expect(longest.utf8.count < RequestLine.maxBytes)
    #expect((RequestLine.format(.hold(count: 999, externalDisplay: true)) ?? "").utf8.count < RequestLine.maxBytes)
}
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `make test`
Expected: FAIL to compile with `cannot find 'RequestLine' in scope`.

- [ ] **Step 3: Write the format**

Create `Sources/LidAwakeCore/RequestLine.swift`:

```swift
import Foundation

/// The one-line request format. Spec 4.4.
///
///     v1 hold <count> [ext]
///     v1 release <finished|waiting|off> [ext]
///
/// `ext` means an external display is in use. Anything else parses as `.none`.
public enum RequestLine {
    /// The guard never reads more than this many bytes of a request.
    public static let maxBytes = 128

    public static func parse(_ text: String) -> Request {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: " ", omittingEmptySubsequences: false)
            .map(String.init)
        guard parts.count == 3 || parts.count == 4, parts[0] == "v1" else { return .none }
        let externalDisplay = parts.count == 4
        if externalDisplay && parts[3] != "ext" { return .none }
        switch parts[1] {
        case "hold":
            guard let count = Int(parts[2]), (1...999).contains(count), String(count) == parts[2] else { return .none }
            return .hold(count: count, externalDisplay: externalDisplay)
        case "release":
            guard let reason = ReleaseReason(rawValue: parts[2]) else { return .none }
            return .release(reason: reason, externalDisplay: externalDisplay)
        default:
            return .none
        }
    }

    /// The line for a request, without a newline. Nil for `.none`, which has no line.
    public static func format(_ request: Request) -> String? {
        switch request {
        case .hold(let count, let externalDisplay):
            return "v1 hold \(count)" + (externalDisplay ? " ext" : "")
        case .release(let reason, let externalDisplay):
            return "v1 release \(reason.rawValue)" + (externalDisplay ? " ext" : "")
        case .none:
            return nil
        }
    }
}
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `make test`
Expected: PASS, ending with `Test run with 47 tests in 0 suites passed`.

- [ ] **Step 5: Commit and push**

```bash
git add Sources/LidAwakeCore/RequestLine.swift Tests/LidAwakeCoreTests/RequestLineTests.swift
git commit -m "Add request line format

Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push
```

---

### Task 5: Status file

**Files:**
- Create: `Sources/LidAwakeCore/StatusFile.swift`
- Test: `Tests/LidAwakeCoreTests/StatusFileTests.swift`

**Interfaces:**
- Consumes: `GuardState`, `Readings`, `Phase`, `StopReason`, `RunRecord` from Task 2.
- Produces: `struct Status` with `init(state: GuardState, readings: Readings, now: Date)` and the fields `v`, `phase`, `switchOn`, `reason`, `lidClosed`, `externalDisplay`, `lidShutSince`, `onCharger`, `batteryPercent`, `heatLevel`, `noticeEndsAt`, `lastRun`, `updatedAt`; `StatusFile.version` (1); `StatusFile.encode(_ status: Status) -> Data`; `StatusFile.decode(_ data: Data) -> Status?`.

- [ ] **Step 1: Write the failing tests**

Create `Tests/LidAwakeCoreTests/StatusFileTests.swift`:

```swift
import Foundation
import Testing
@testable import LidAwakeCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func sampleStatus() -> Status {
    var state = GuardState()
    state.phase = .notice
    state.reason = .tooWarm
    state.lidShutSince = now.addingTimeInterval(-600)
    state.noticeEndsAt = now.addingTimeInterval(15)
    state.lastRun = RunRecord(lidShutAt: now.addingTimeInterval(-9000), endedAt: now.addingTimeInterval(-8000),
                              reason: .finished, batteryAtShut: 90, batteryAtEnd: 84)
    let readings = Readings(request: .hold(count: 2, externalDisplay: false), lidClosed: true, externalDisplay: false,
                            onCharger: false, batteryPercent: 71, heatLevel: 1)
    return Status(state: state, readings: readings, now: now)
}

@Test func statusIsBuiltFromStateAndReadings() {
    let status = sampleStatus()
    #expect(status.v == 1)
    #expect(status.phase == .notice)
    #expect(status.switchOn)
    #expect(status.reason == .tooWarm)
    #expect(status.lidClosed)
    #expect(status.batteryPercent == 71)
    #expect(status.heatLevel == 1)
    #expect(status.updatedAt == now)
}

@Test func statusSurvivesARoundTrip() {
    let status = sampleStatus()
    #expect(StatusFile.decode(StatusFile.encode(status)) == status)
}

@Test func anIdleStatusWithNothingOptionalRoundTrips() {
    let readings = Readings(request: .none, lidClosed: false, externalDisplay: false,
                            onCharger: true, batteryPercent: 100, heatLevel: 0)
    let status = Status(state: GuardState(), readings: readings, now: now)
    #expect(!status.switchOn)
    #expect(StatusFile.decode(StatusFile.encode(status)) == status)
}

@Test func datesAreWrittenAsSecondsSince1970() throws {
    let object = try JSONSerialization.jsonObject(with: StatusFile.encode(sampleStatus())) as? [String: Any]
    #expect(object?["updatedAt"] as? Double == 1_800_000_000)
    #expect(object?["phase"] as? String == "notice")
    #expect(object?["reason"] as? String == "tooWarm")
}

@Test func rejectsOtherVersionsAndGarbage() {
    #expect(StatusFile.decode(Data("not json".utf8)) == nil)
    #expect(StatusFile.decode(Data("{}".utf8)) == nil)
    var object = (try? JSONSerialization.jsonObject(with: StatusFile.encode(sampleStatus())) as? [String: Any]) ?? [:]
    object["v"] = 2
    let other = (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    #expect(StatusFile.decode(other) == nil)
}
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `make test`
Expected: FAIL to compile with `cannot find 'Status' in scope`.

- [ ] **Step 3: Write the status file**

Create `Sources/LidAwakeCore/StatusFile.swift`:

```swift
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
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `make test`
Expected: PASS, ending with `Test run with 52 tests in 0 suites passed`.

- [ ] **Step 5: Commit and push**

```bash
git add Sources/LidAwakeCore/StatusFile.swift Tests/LidAwakeCoreTests/StatusFileTests.swift
git commit -m "Add status file

Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push
```

---

### Task 6: Guard arguments

**Files:**
- Modify: `Package.swift` (replace the whole file)
- Create: `Sources/LidAwakeGuard/Arguments.swift`
- Create: `Sources/LidAwakeGuard/main.swift` (a stand-in until Task 9)
- Test: `Tests/LidAwakeGuardTests/ArgumentsTests.swift`

**Interfaces:**
- Consumes: `Limits` from Task 2.
- Produces:
  - `struct FakeReadings` — `lidClosed: Bool = false`, `onCharger: Bool = false`, `batteryPercent: Int = 80`, `heatLevel: Int = 0`.
  - `struct ArgumentError: Error` with `description: String`.
  - `struct Arguments` — `ownerUID: uid_t`, `dryRun: Bool`, `runDirectory: String`, `limits: Limits`, `fake: FakeReadings?`; `static let installedRunDirectory = "/var/run/lid-awake"`; `static let installedLogPath = "/var/log/lid-awake.log"`; `static func parse(_ arguments: [String], currentUID: uid_t) throws -> Arguments`; `static func parseFake(_ text: String) throws -> FakeReadings`.
  - The test target `LidAwakeGuardTests`, which imports the guard with `@testable import LidAwakeGuard`.

- [ ] **Step 1: Add the guard targets and write the failing tests**

Replace `Package.swift` with:

```swift
// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "lid-awake",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "lid-awake-guard", targets: ["LidAwakeGuard"]),
    ],
    targets: [
        .target(name: "LidAwakeCore"),
        .executableTarget(name: "LidAwakeGuard", dependencies: ["LidAwakeCore"]),
        .testTarget(name: "LidAwakeCoreTests", dependencies: ["LidAwakeCore"]),
        .testTarget(name: "LidAwakeGuardTests", dependencies: ["LidAwakeGuard", "LidAwakeCore"]),
    ],
    swiftLanguageModes: [.v5]
)
```

Create `Sources/LidAwakeGuard/main.swift` with this stand-in, so the target builds:

```swift
print("lid-awake-guard: not built yet")
```

Create `Tests/LidAwakeGuardTests/ArgumentsTests.swift`:

```swift
import Foundation
import Testing
import LidAwakeCore
@testable import LidAwakeGuard

@Test func theInstalledFormNeedsOnlyTheUserID() throws {
    let arguments = try Arguments.parse(["--uid", "501"], currentUID: 0)
    #expect(arguments.ownerUID == 501)
    #expect(!arguments.dryRun)
    #expect(arguments.runDirectory == "/var/run/lid-awake")
    #expect(arguments.limits == Limits())
    #expect(arguments.fake == nil)
}

@Test func limitsCanBeSetFromTheLaunchFile() throws {
    let arguments = try Arguments.parse(
        ["--uid", "501", "--battery-floor", "30", "--time-limit", "120", "--heat-window", "60"], currentUID: 0)
    #expect(arguments.limits.batteryFloorPercent == 30)
    #expect(arguments.limits.timeLimit == 120)
    #expect(arguments.limits.heatOnBatteryWindow == 60)
    #expect(arguments.limits.noticePeriod == 15)
}

@Test func aDryRunDefaultsToTheCurrentUserAndATemporaryFolder() throws {
    let arguments = try Arguments.parse(["--dry-run"], currentUID: 501)
    #expect(arguments.dryRun)
    #expect(arguments.ownerUID == 501)
    #expect(arguments.runDirectory.hasSuffix("lid-awake-dry-run"))
    #expect(arguments.runDirectory != Arguments.installedRunDirectory)
}

@Test func aDryRunAcceptsFakeReadingsInAnyOrder() throws {
    let arguments = try Arguments.parse(
        ["--fake", "battery=15,heat=2,lid=shut,charger=on", "--run-dir", "/tmp/x", "--dry-run"], currentUID: 501)
    #expect(arguments.fake == FakeReadings(lidClosed: true, onCharger: true, batteryPercent: 15, heatLevel: 2))
    #expect(arguments.runDirectory == "/tmp/x")
}

@Test func fakeReadingsDefaultToAnOpenLidOnBattery() throws {
    #expect(try Arguments.parseFake("heat=1") == FakeReadings(lidClosed: false, onCharger: false, batteryPercent: 80, heatLevel: 1))
}

@Test(arguments: [
    [],                                              // no user id
    ["--uid"],                                       // missing value
    ["--uid", "abc"],
    ["--uid", "-1"],
    ["--uid", "0"],                                  // root may not be the request owner
    ["--uid", "501", "--fake", "battery=15"],        // simulated readings need --dry-run
    ["--uid", "501", "--run-dir", "/tmp/x"],         // so does a different folder
    ["--uid", "501", "--verbose"],
    ["--uid", "501", "--battery-floor", "4"],
    ["--uid", "501", "--battery-floor", "96"],
    ["--uid", "501", "--battery-floor", "twenty"],
    ["--uid", "501", "--time-limit", "59"],
    ["--uid", "501", "--time-limit", "86401"],
    ["--uid", "501", "--heat-window", "-1"],
    ["--dry-run", "--fake", "battery=101"],
    ["--dry-run", "--fake", "heat=4"],
    ["--dry-run", "--fake", "lid=ajar"],
    ["--dry-run", "--fake", "battery"],
    ["--dry-run", "--fake", "volume=3"],
    ["--dry-run", "--fake"],
])
func refusesBadArguments(_ arguments: [String]) {
    #expect(throws: ArgumentError.self) {
        try Arguments.parse(arguments, currentUID: 501)
    }
}
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `make test`
Expected: FAIL to compile with `cannot find 'Arguments' in scope`.

- [ ] **Step 3: Write the arguments**

Create `Sources/LidAwakeGuard/Arguments.swift`:

```swift
import Foundation
import LidAwakeCore

/// Readings given on the command line in place of the Mac's sensors. Dry-run only.
struct FakeReadings: Equatable {
    var lidClosed = false
    var onCharger = false
    var batteryPercent = 80
    var heatLevel = 0
}

struct ArgumentError: Error, Equatable, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// The guard's start-up arguments. Spec 3.4: the limits are set here, in the
/// root-owned launch file, and nowhere else.
struct Arguments: Equatable {
    static let installedRunDirectory = "/var/run/lid-awake"
    static let installedLogPath = "/var/log/lid-awake.log"

    /// The user whose request file the guard accepts.
    var ownerUID: uid_t
    var dryRun = false
    var runDirectory = Arguments.installedRunDirectory
    var limits = Limits()
    var fake: FakeReadings? = nil

    static func parse(_ arguments: [String], currentUID: uid_t) throws -> Arguments {
        var uid: uid_t? = nil
        var dryRun = false
        var runDirectory: String? = nil
        var limits = Limits()
        var fake: FakeReadings? = nil

        var index = 0
        func value(of flag: String) throws -> String {
            index += 1
            guard index < arguments.count else { throw ArgumentError("\(flag) needs a value") }
            return arguments[index]
        }
        func number(of flag: String, in range: ClosedRange<Int>) throws -> Int {
            let text = try value(of: flag)
            guard let number = Int(text), range.contains(number) else {
                throw ArgumentError("\(flag) must be a whole number from \(range.lowerBound) to \(range.upperBound), not '\(text)'")
            }
            return number
        }

        while index < arguments.count {
            let flag = arguments[index]
            switch flag {
            case "--dry-run":
                dryRun = true
            case "--uid":
                let text = try value(of: flag)
                guard let parsed = uid_t(text) else { throw ArgumentError("--uid must be a user id, not '\(text)'") }
                uid = parsed
            case "--run-dir":
                runDirectory = try value(of: flag)
            case "--battery-floor":
                limits.batteryFloorPercent = try number(of: flag, in: 5...95)
            case "--time-limit":
                limits.timeLimit = TimeInterval(try number(of: flag, in: 60...86_400))
            case "--heat-window":
                limits.heatOnBatteryWindow = TimeInterval(try number(of: flag, in: 0...3_600))
            case "--fake":
                fake = try parseFake(try value(of: flag))
            default:
                throw ArgumentError("unknown argument '\(flag)'")
            }
            index += 1
        }

        if dryRun {
            return Arguments(ownerUID: uid ?? currentUID, dryRun: true,
                             runDirectory: runDirectory ?? NSTemporaryDirectory() + "lid-awake-dry-run",
                             limits: limits, fake: fake)
        }
        // The installed guard only ever reads real sensors and its fixed folder.
        guard fake == nil else { throw ArgumentError("--fake is only allowed with --dry-run") }
        guard runDirectory == nil else { throw ArgumentError("--run-dir is only allowed with --dry-run") }
        guard let uid else { throw ArgumentError("--uid is required") }
        guard uid != 0 else { throw ArgumentError("--uid must be the user's id, not root's") }
        return Arguments(ownerUID: uid, limits: limits)
    }

    /// `battery=15,heat=2,lid=shut,charger=on`, in any order, each part optional.
    static func parseFake(_ text: String) throws -> FakeReadings {
        var fake = FakeReadings()
        for part in text.split(separator: ",", omittingEmptySubsequences: false) {
            let pair = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard pair.count == 2 else { throw ArgumentError("--fake part '\(part)' must look like key=value") }
            switch (pair[0], pair[1]) {
            case ("lid", "shut"): fake.lidClosed = true
            case ("lid", "open"): fake.lidClosed = false
            case ("charger", "on"): fake.onCharger = true
            case ("charger", "off"): fake.onCharger = false
            case ("battery", let value):
                guard let percent = Int(value), (0...100).contains(percent) else {
                    throw ArgumentError("--fake battery must be 0 to 100, not '\(value)'")
                }
                fake.batteryPercent = percent
            case ("heat", let value):
                guard let level = Int(value), (0...3).contains(level) else {
                    throw ArgumentError("--fake heat must be 0 to 3, not '\(value)'")
                }
                fake.heatLevel = level
            default:
                throw ArgumentError("--fake does not understand '\(part)'")
            }
        }
        return fake
    }
}
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `make test`
Expected: PASS, ending with `Test run with 58 tests in 0 suites passed`.

- [ ] **Step 5: Commit and push**

```bash
git add Package.swift Sources/LidAwakeGuard Tests/LidAwakeGuardTests
git commit -m "Add guard arguments

Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push
```

---

### Task 7: Request reader

The guard runs as root and reads a file the user's account controls, so this file is treated as hostile input.

**Files:**
- Create: `Sources/LidAwakeGuard/RequestReader.swift`
- Create: `Tests/LidAwakeGuardTests/Support.swift`
- Test: `Tests/LidAwakeGuardTests/RequestReaderTests.swift`

**Interfaces:**
- Consumes: `Request`, `RequestLine.parse`, `RequestLine.maxBytes` from Tasks 2 and 4.
- Produces:
  - `RequestReader.read(path: String, ownerUID: uid_t, now: Date, timeout: TimeInterval) -> Request`.
  - Test helpers `makeTemporaryDirectory() -> String` and `write(_ text: String, to path: String, modified: Date = Date())`, used by Tasks 8 and 9.

- [ ] **Step 1: Write the helpers and the failing tests**

Create `Tests/LidAwakeGuardTests/Support.swift`:

```swift
import Foundation

/// A fresh folder under the system temporary directory. The caller removes it.
func makeTemporaryDirectory() -> String {
    let path = NSTemporaryDirectory() + "lid-awake-tests-" + UUID().uuidString
    try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    return path
}

func write(_ text: String, to path: String, modified: Date = Date()) {
    FileManager.default.createFile(atPath: path, contents: Data(text.utf8))
    try? FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: path)
}
```

Create `Tests/LidAwakeGuardTests/RequestReaderTests.swift`:

```swift
import Foundation
import Testing
import LidAwakeCore
@testable import LidAwakeGuard

private let hold = Request.hold(count: 1, externalDisplay: false)

private func read(_ path: String, owner: uid_t = getuid(), now: Date = Date()) -> Request {
    RequestReader.read(path: path, ownerUID: owner, now: now, timeout: 30)
}

@Test func readsAFreshRequest() {
    let directory = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: directory) }
    write("v1 hold 1\n", to: directory + "/hold")
    #expect(read(directory + "/hold") == hold)
}

@Test func aMissingFileIsNoRequest() {
    let directory = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: directory) }
    #expect(read(directory + "/hold") == .none)
}

@Test func aRequestIsFreshForThirtySeconds() {
    let directory = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: directory) }
    let now = Date()
    write("v1 hold 1", to: directory + "/hold", modified: now.addingTimeInterval(-29))
    #expect(read(directory + "/hold", now: now) == hold)
    write("v1 hold 1", to: directory + "/hold", modified: now.addingTimeInterval(-31))
    #expect(read(directory + "/hold", now: now) == .none)
}

@Test func aModificationTimeInTheFutureIsRefused() {
    let directory = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: directory) }
    let now = Date()
    write("v1 hold 1", to: directory + "/hold", modified: now.addingTimeInterval(3600))
    #expect(read(directory + "/hold", now: now) == .none)
    write("v1 hold 1", to: directory + "/hold", modified: now.addingTimeInterval(1))
    #expect(read(directory + "/hold", now: now) == hold)
}

@Test func aFileOwnedBySomeoneElseIsRefused() {
    let directory = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: directory) }
    write("v1 hold 1", to: directory + "/hold")
    #expect(read(directory + "/hold", owner: getuid() + 1) == .none)
}

@Test func aSymbolicLinkIsRefused() throws {
    let directory = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: directory) }
    write("v1 hold 1", to: directory + "/real")
    try FileManager.default.createSymbolicLink(atPath: directory + "/hold", withDestinationPath: directory + "/real")
    #expect(read(directory + "/real") == hold)
    #expect(read(directory + "/hold") == .none)
}

@Test func aFolderInPlaceOfTheFileIsRefused() throws {
    let directory = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: directory) }
    try FileManager.default.createDirectory(atPath: directory + "/hold", withIntermediateDirectories: false)
    #expect(read(directory + "/hold") == .none)
}

@Test func aNamedPipeDoesNotBlockAndIsRefused() {
    let directory = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: directory) }
    #expect(mkfifo(directory + "/hold", 0o644) == 0)
    #expect(read(directory + "/hold") == .none)
}

@Test func oversizedEmptyAndUnreadableContentIsRefused() {
    let directory = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: directory) }
    write("v1 hold 1" + String(repeating: " ", count: 200), to: directory + "/hold")
    #expect(read(directory + "/hold") == .none)
    write("", to: directory + "/hold")
    #expect(read(directory + "/hold") == .none)
    FileManager.default.createFile(atPath: directory + "/hold", contents: Data([0xFF, 0xFE, 0xFD]))
    #expect(read(directory + "/hold") == .none)
    write("please stay awake", to: directory + "/hold")
    #expect(read(directory + "/hold") == .none)
}
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `make test`
Expected: FAIL to compile with `cannot find 'RequestReader' in scope`.

- [ ] **Step 3: Write the reader**

Create `Sources/LidAwakeGuard/RequestReader.swift`:

```swift
import Foundation
import LidAwakeCore

/// Reads the app's request file as untrusted input. Spec 4.4.
enum RequestReader {
    /// A modification time this far in the future is still accepted, to allow for clock rounding.
    static let futureSkew: TimeInterval = 2

    static func read(path: String, ownerUID: uid_t, now: Date, timeout: TimeInterval) -> Request {
        // O_NOFOLLOW refuses a symbolic link; O_NONBLOCK keeps a planted pipe from blocking the guard.
        let descriptor = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return .none }
        defer { close(descriptor) }

        var info = stat()
        guard fstat(descriptor, &info) == 0,
              (info.st_mode & S_IFMT) == S_IFREG,
              info.st_uid == ownerUID else { return .none }

        let modified = Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec)
                            + TimeInterval(info.st_mtimespec.tv_nsec) / 1_000_000_000)
        let age = now.timeIntervalSince(modified)
        // A time in the future would otherwise keep a dead app's request fresh for ever.
        guard age >= -futureSkew, age <= timeout else { return .none }

        var buffer = [UInt8](repeating: 0, count: RequestLine.maxBytes + 1)
        let count = Darwin.read(descriptor, &buffer, buffer.count)
        guard count > 0, count <= RequestLine.maxBytes,
              let text = String(bytes: buffer[0..<count], encoding: .utf8) else { return .none }
        return RequestLine.parse(text)
    }
}
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `make test`
Expected: PASS, ending with `Test run with 67 tests in 0 suites passed`.

- [ ] **Step 5: Commit and push**

```bash
git add Sources/LidAwakeGuard/RequestReader.swift Tests/LidAwakeGuardTests/Support.swift Tests/LidAwakeGuardTests/RequestReaderTests.swift
git commit -m "Add request reader

Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push
```

---

### Task 8: Run directory and log

**Files:**
- Create: `Sources/LidAwakeGuard/RunDirectory.swift`
- Create: `Sources/LidAwakeGuard/GuardLog.swift`
- Test: `Tests/LidAwakeGuardTests/RunDirectoryTests.swift`
- Test: `Tests/LidAwakeGuardTests/GuardLogTests.swift`

**Interfaces:**
- Consumes: `makeTemporaryDirectory()` from Task 7.
- Produces:
  - `RunDirectory.Paths` — `request: String`, `status: String`.
  - `RunDirectory.SetupError: Error` with `description: String`.
  - `RunDirectory.prepare(_ directory: String, ownerUID: uid_t, changeOwner: Bool) throws -> RunDirectory.Paths`. The request path is `<directory>/request/hold`; the status path is `<directory>/status.json`.
  - `final class GuardLog` — `init(path: String?, maxBytes: Int = 1_000_000)`, `func write(_ message: String, now: Date = Date())`. A nil path prints to standard output.

- [ ] **Step 1: Write the failing tests**

Create `Tests/LidAwakeGuardTests/RunDirectoryTests.swift`:

```swift
import Foundation
import Testing
@testable import LidAwakeGuard

private func mode(_ path: String) -> Int {
    ((try? FileManager.default.attributesOfItem(atPath: path)[.posixPermissions]) as? Int) ?? -1
}

@Test func preparesBothFoldersAndNamesTheFiles() throws {
    let base = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: base) }
    let directory = base + "/run"
    let paths = try RunDirectory.prepare(directory, ownerUID: getuid(), changeOwner: false)
    #expect(paths == RunDirectory.Paths(request: directory + "/request/hold", status: directory + "/status.json"))
    #expect(mode(directory) == 0o755)
    #expect(mode(directory + "/request") == 0o755)
}

@Test func preparingTwiceIsFineAndRepairsPermissions() throws {
    let base = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: base) }
    let directory = base + "/run"
    _ = try RunDirectory.prepare(directory, ownerUID: getuid(), changeOwner: false)
    try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: directory + "/request")
    _ = try RunDirectory.prepare(directory, ownerUID: getuid(), changeOwner: false)
    #expect(mode(directory + "/request") == 0o755)
}

@Test func refusesAFileOrALinkWhereAFolderBelongs() throws {
    let base = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: base) }
    let directory = base + "/run"
    try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: false)
    FileManager.default.createFile(atPath: directory + "/request", contents: nil)
    #expect(throws: RunDirectory.SetupError.self) {
        try RunDirectory.prepare(directory, ownerUID: getuid(), changeOwner: false)
    }
    try FileManager.default.removeItem(atPath: directory + "/request")
    try FileManager.default.createSymbolicLink(atPath: directory + "/request", withDestinationPath: base)
    #expect(throws: RunDirectory.SetupError.self) {
        try RunDirectory.prepare(directory, ownerUID: getuid(), changeOwner: false)
    }
}

@Test func failsWhenTheParentDoesNotExist() {
    #expect(throws: RunDirectory.SetupError.self) {
        try RunDirectory.prepare("/nonexistent-\(UUID().uuidString)/run", ownerUID: getuid(), changeOwner: false)
    }
}
```

Create `Tests/LidAwakeGuardTests/GuardLogTests.swift`:

```swift
import Foundation
import Testing
@testable import LidAwakeGuard

@Test func appendsOneTimestampedLinePerMessage() throws {
    let directory = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: directory) }
    let path = directory + "/guard.log"
    let log = GuardLog(path: path)
    log.write("first", now: Date(timeIntervalSince1970: 1_800_000_000))
    log.write("second", now: Date(timeIntervalSince1970: 1_800_000_005))
    let lines = try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n")
    #expect(lines == ["2027-01-15T08:00:00Z first", "2027-01-15T08:00:05Z second"])
}

@Test func keepsOnePreviousFileWhenTheLogIsFull() throws {
    let directory = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: directory) }
    let path = directory + "/guard.log"
    let log = GuardLog(path: path, maxBytes: 100)
    for number in 1...10 { log.write("message number \(number) with some padding to fill the file") }
    let current = try String(contentsOfFile: path, encoding: .utf8)
    let previous = try String(contentsOfFile: path + ".1", encoding: .utf8)
    #expect(current.contains("message number 10"))
    #expect(!current.contains("message number 1 "))
    #expect(previous.utf8.count <= 200)
    #expect(try FileManager.default.contentsOfDirectory(atPath: directory).sorted() == ["guard.log", "guard.log.1"])
}
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `make test`
Expected: FAIL to compile with `cannot find 'RunDirectory' in scope` and `cannot find 'GuardLog' in scope`.

- [ ] **Step 3: Write both files**

Create `Sources/LidAwakeGuard/RunDirectory.swift`:

```swift
import Foundation

/// The folder the guard and the app meet in. Spec 4.4.
///
///     <directory>/              owned by root: the guard writes status.json here
///     <directory>/request/      owned by the user: the app writes `hold` here
enum RunDirectory {
    struct Paths: Equatable {
        let request: String
        let status: String
    }

    struct SetupError: Error, CustomStringConvertible {
        let description: String
    }

    static func prepare(_ directory: String, ownerUID: uid_t, changeOwner: Bool) throws -> Paths {
        let requestDirectory = directory + "/request"
        try makeDirectory(directory)
        try makeDirectory(requestDirectory)
        if changeOwner {
            guard chown(directory, 0, 0) == 0 else {
                throw SetupError(description: "cannot make root the owner of \(directory)")
            }
            // gid -1 leaves the group as it is.
            guard chown(requestDirectory, ownerUID, gid_t.max) == 0 else {
                throw SetupError(description: "cannot give \(requestDirectory) to user \(ownerUID)")
            }
        }
        return Paths(request: requestDirectory + "/hold", status: directory + "/status.json")
    }

    private static func makeDirectory(_ path: String) throws {
        if mkdir(path, 0o755) != 0 && errno != EEXIST {
            throw SetupError(description: "cannot create \(path): \(String(cString: strerror(errno)))")
        }
        var info = stat()
        guard lstat(path, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR else {
            throw SetupError(description: "\(path) exists and is not a folder")
        }
        guard chmod(path, 0o755) == 0 else {
            throw SetupError(description: "cannot set permissions on \(path)")
        }
    }
}
```

Create `Sources/LidAwakeGuard/GuardLog.swift`:

```swift
import Foundation

/// A small append-only log. With no path it prints, which is what dry-run uses.
final class GuardLog {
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
        rotateIfNeeded(path)
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            FileManager.default.createFile(atPath: path, contents: Data(line.utf8),
                                           attributes: [.posixPermissions: 0o644])
        }
    }

    /// Keeps one previous file, so the log never uses more than twice `maxBytes`.
    private func rotateIfNeeded(_ path: String) {
        let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
        guard size >= maxBytes else { return }
        let previous = path + ".1"
        try? FileManager.default.removeItem(atPath: previous)
        try? FileManager.default.moveItem(atPath: path, toPath: previous)
    }
}
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `make test`
Expected: PASS, ending with `Test run with 73 tests in 0 suites passed`.

- [ ] **Step 5: Commit and push**

```bash
git add Sources/LidAwakeGuard/RunDirectory.swift Sources/LidAwakeGuard/GuardLog.swift Tests/LidAwakeGuardTests/RunDirectoryTests.swift Tests/LidAwakeGuardTests/GuardLogTests.swift
git commit -m "Add run directory and guard log

Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push
```

---

### Task 9: Sensors, switch, loop and entry point

**Files:**
- Create: `Sources/LidAwakeGuard/Sensors.swift`
- Create: `Sources/LidAwakeGuard/SleepSwitch.swift`
- Create: `Sources/LidAwakeGuard/GuardLoop.swift`
- Create: `Sources/LidAwakeGuard/GuardMain.swift`
- Modify: `Sources/LidAwakeGuard/main.swift` (replace the stand-in)
- Create: `Tests/LidAwakeGuardTests/RecordingSwitch.swift`
- Test: `Tests/LidAwakeGuardTests/GuardLoopTests.swift`

**Interfaces:**
- Consumes: everything from Tasks 2 to 8.
- Produces:
  - `protocol Sensors` — `lidClosed() -> Bool`, `power() -> (onCharger: Bool, batteryPercent: Int)`, `heatLevel() -> Int`; `struct SystemSensors`; `final class FakeSensors` with `var readings: FakeReadings` and `init(_ readings: FakeReadings)`.
  - `func powerRootProperty(_ key: String) -> Any?`.
  - `protocol SleepSwitch: AnyObject` — `var isOn: Bool? { get }`, `set(on: Bool)`, `sleepNow()`; `final class PmsetSwitch` and `final class DryRunSwitch`, both `init(log: GuardLog)`.
  - `final class GuardLoop` — `init(configuration: GuardLoop.Configuration, sensors: Sensors, sleepSwitch: SleepSwitch, log: GuardLog)`, `start(now:)`, `tick(now:)`, `stop(now:)`, `private(set) var state: GuardState`; `GuardLoop.Configuration` has `requestPath`, `statusPath`, `ownerUID`, `limits`.
  - `GuardMain.run() -> Never`.
  - The executable `lid-awake-guard`, with `--dry-run`.

- [ ] **Step 1: Write the test double and the failing tests**

Create `Tests/LidAwakeGuardTests/RecordingSwitch.swift`:

```swift
import Foundation
@testable import LidAwakeGuard

/// A switch that records what it was told and can be changed behind the guard's back.
final class RecordingSwitch: SleepSwitch {
    var isOn: Bool?
    var calls: [String] = []

    func set(on: Bool) {
        isOn = on
        calls.append(on ? "on" : "off")
    }

    func sleepNow() {
        calls.append("sleep")
    }
}
```

Create `Tests/LidAwakeGuardTests/GuardLoopTests.swift`:

```swift
import Foundation
import Testing
import LidAwakeCore
@testable import LidAwakeGuard

/// A guard wired to fakes, with its two files in a temporary folder.
private final class Rig {
    let directory = makeTemporaryDirectory()
    let sensors = FakeSensors(FakeReadings())
    let sleepSwitch = RecordingSwitch()
    let loop: GuardLoop
    var requestPath: String { directory + "/hold" }
    var statusPath: String { directory + "/status.json" }
    var logPath: String { directory + "/guard.log" }

    init(statusPath: String? = nil) {
        let directory = self.directory
        loop = GuardLoop(
            configuration: .init(requestPath: directory + "/hold", statusPath: statusPath ?? directory + "/status.json",
                                 ownerUID: getuid(), limits: Limits()),
            sensors: sensors, sleepSwitch: sleepSwitch, log: GuardLog(path: directory + "/guard.log"))
    }

    deinit { try? FileManager.default.removeItem(atPath: directory) }

    func request(_ line: String) { write(line, to: requestPath) }
    func status() -> Status? { FileManager.default.contents(atPath: statusPath).flatMap(StatusFile.decode) }
    func log() -> String { (try? String(contentsOfFile: logPath, encoding: .utf8)) ?? "" }
}

@Test func startingTurnsTheSwitchOffWhateverWasLeftBehind() {
    let rig = Rig()
    rig.sleepSwitch.isOn = true
    rig.loop.start()
    #expect(rig.sleepSwitch.calls == ["off"])
    #expect(rig.sleepSwitch.isOn == false)
}

@Test func aHoldRequestTurnsTheSwitchOnAndIsReported() {
    let rig = Rig()
    rig.loop.start()
    rig.request("v1 hold 2")
    rig.loop.tick()
    #expect(rig.sleepSwitch.isOn == true)
    #expect(rig.status()?.phase == .holding)
    #expect(rig.status()?.switchOn == true)
    #expect(rig.log().contains("idle -> holding"))
}

@Test func withoutARequestTheSwitchStaysOff() {
    let rig = Rig()
    rig.loop.start()
    rig.loop.tick()
    #expect(rig.sleepSwitch.calls == ["off"])
    #expect(rig.status()?.phase == .idle)
}

@Test func aReleaseWithTheLidShutTurnsTheSwitchOffThenSleeps() {
    let rig = Rig()
    rig.loop.start()
    rig.request("v1 hold 1")
    rig.loop.tick()
    rig.sensors.readings.lidClosed = true
    rig.loop.tick()
    rig.request("v1 release finished")
    rig.loop.tick()
    #expect(rig.sleepSwitch.calls == ["off", "on", "off", "sleep"])
    #expect(rig.status()?.lastRun?.reason == .finished)
    #expect(rig.log().contains("holding -> idle reason=finished lid=shut"))
}

@Test func anUnreadableBatteryNeverTurnsTheSwitchOn() {
    let rig = Rig()
    rig.sensors.readings.batteryPercent = 0   // what SystemSensors reports when it cannot read the battery
    rig.loop.start()
    rig.request("v1 hold 1")
    rig.loop.tick()
    #expect(rig.sleepSwitch.isOn == false)
    #expect(rig.status()?.reason == .batteryLow)
}

@Test func theDisplayStateOutlivesASilentApp() throws {
    let rig = Rig()
    rig.loop.start()
    rig.sensors.readings.lidClosed = true
    rig.request("v1 hold 1 ext")
    rig.loop.tick()
    try FileManager.default.removeItem(atPath: rig.requestPath)
    rig.loop.tick()
    // The app is gone at a desk with a monitor: switch off, but the Mac is not put to sleep.
    #expect(rig.sleepSwitch.calls == ["off", "on", "off"])
    #expect(rig.status()?.externalDisplay == true)
}

@Test func aSwitchChangedBehindTheGuardsBackIsPutRight() {
    let rig = Rig()
    rig.loop.start()
    rig.request("v1 hold 1")
    rig.loop.tick()
    rig.sleepSwitch.isOn = false
    rig.request("v1 hold 1")
    rig.loop.tick()
    #expect(rig.sleepSwitch.isOn == true)

    rig.request("v1 release off")
    rig.loop.tick()
    rig.sleepSwitch.isOn = true
    rig.loop.tick()
    #expect(rig.sleepSwitch.isOn == false)
}

@Test func aStatusFileThatCannotBeWrittenDoesNotStopTheGuard() {
    let rig = Rig(statusPath: "/nonexistent-\(UUID().uuidString)/status.json")
    rig.loop.start()
    rig.request("v1 hold 1")
    rig.loop.tick()
    rig.loop.tick()
    #expect(rig.sleepSwitch.isOn == true)
    #expect(rig.log().components(separatedBy: "cannot write status").count == 2)
}

@Test func heatChangesAreLogged() {
    let rig = Rig()
    rig.loop.start()
    rig.loop.tick()
    rig.sensors.readings.heatLevel = 1
    rig.loop.tick()
    #expect(rig.log().contains("heat 0 -> 1 lid=open charger=off"))
}

@Test func stoppingTurnsTheSwitchOff() {
    let rig = Rig()
    rig.loop.start()
    rig.request("v1 hold 1")
    rig.loop.tick()
    rig.loop.stop()
    #expect(rig.sleepSwitch.isOn == false)
    #expect(rig.sleepSwitch.calls.last == "off")
}
```

- [ ] **Step 2: Run the tests to see them fail**

Run: `make test`
Expected: FAIL to compile with `cannot find type 'SleepSwitch' in scope` and `cannot find 'GuardLoop' in scope`.

- [ ] **Step 3: Write the sensors and the switch**

Create `Sources/LidAwakeGuard/Sensors.swift`:

```swift
import Foundation
import IOKit
import IOKit.ps

/// What the guard measures itself. The display state is not here: the app
/// reports it in the request, because the guard runs outside the desktop session.
protocol Sensors {
    func lidClosed() -> Bool
    func power() -> (onCharger: Bool, batteryPercent: Int)
    /// 0 nominal, 1 fair, 2 serious, 3 critical.
    func heatLevel() -> Int
}

/// One property of the power-management root in the I/O registry.
func powerRootProperty(_ key: String) -> Any? {
    let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    guard root != 0 else { return nil }
    defer { IOObjectRelease(root) }
    return IORegistryEntryCreateCFProperty(root, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
}

/// The Mac's real sensors. Every reading that cannot be taken falls back to
/// the value that makes the guard stricter.
struct SystemSensors: Sensors {
    func lidClosed() -> Bool {
        // Unknown counts as closed, so the lid-shut rules apply.
        (powerRootProperty("AppleClamshellState") as? Bool) ?? true
    }

    func power() -> (onCharger: Bool, batteryPercent: Int) {
        // Unknown counts as an empty battery, so the switch stays off.
        let unknown = (onCharger: false, batteryPercent: 0)
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return unknown }
        for source in sources {
            guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = info[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = info[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            let onCharger = info[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            return (onCharger, current * 100 / maximum)
        }
        return unknown
    }

    func heatLevel() -> Int {
        ProcessInfo.processInfo.thermalState.rawValue
    }
}

/// Fixed readings for dry runs and tests.
final class FakeSensors: Sensors {
    var readings: FakeReadings

    init(_ readings: FakeReadings) {
        self.readings = readings
    }

    func lidClosed() -> Bool { readings.lidClosed }
    func power() -> (onCharger: Bool, batteryPercent: Int) { (readings.onCharger, readings.batteryPercent) }
    func heatLevel() -> Int { readings.heatLevel }
}
```

Create `Sources/LidAwakeGuard/SleepSwitch.swift`:

```swift
import Foundation

/// The lid-sleep switch and the "sleep now" command.
protocol SleepSwitch: AnyObject {
    /// The switch as the system reports it. Nil when it cannot be read and was never set.
    var isOn: Bool? { get }
    func set(on: Bool)
    func sleepNow()
}

/// The real switch: `pmset disablesleep`. Needs root.
final class PmsetSwitch: SleepSwitch {
    private let log: GuardLog
    private var lastSet: Bool?

    init(log: GuardLog) {
        self.log = log
    }

    var isOn: Bool? {
        (powerRootProperty("SleepDisabled") as? Bool) ?? lastSet
    }

    func set(on: Bool) {
        if run(["-a", "disablesleep", on ? "1" : "0"]) { lastSet = on }
    }

    func sleepNow() {
        run(["sleepnow"])
    }

    @discardableResult
    private func run(_ arguments: [String]) -> Bool {
        let command = "pmset " + arguments.joined(separator: " ")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            log.write("\(command) could not start: \(error.localizedDescription)")
            return false
        }
        guard process.terminationStatus == 0 else {
            log.write("\(command) failed with status \(process.terminationStatus)")
            return false
        }
        return true
    }
}

/// Dry run: says what it would do and remembers it.
final class DryRunSwitch: SleepSwitch {
    private let log: GuardLog
    private(set) var isOn: Bool?

    init(log: GuardLog) {
        self.log = log
    }

    func set(on: Bool) {
        isOn = on
        log.write("dry run: would run pmset -a disablesleep \(on ? 1 : 0)")
    }

    func sleepNow() {
        log.write("dry run: would run pmset sleepnow")
    }
}
```

- [ ] **Step 4: Write the loop and the entry point**

Create `Sources/LidAwakeGuard/GuardLoop.swift`:

```swift
import Foundation
import LidAwakeCore

/// One guard: reads, decides, acts, reports. Spec 4.2.
final class GuardLoop {
    struct Configuration {
        var requestPath: String
        var statusPath: String
        var ownerUID: uid_t
        var limits: Limits
    }

    private let configuration: Configuration
    private let sensors: Sensors
    private let sleepSwitch: SleepSwitch
    private let log: GuardLog

    private(set) var state = GuardState()
    /// The display state from the last request that carried one. It outlives a
    /// silent app, so a crash at a desk with a monitor never sleeps the Mac.
    private var externalDisplay = false
    private var lastHeatLevel: Int?
    private var statusWriteFailed = false

    init(configuration: Configuration, sensors: Sensors, sleepSwitch: SleepSwitch, log: GuardLog) {
        self.configuration = configuration
        self.sensors = sensors
        self.sleepSwitch = sleepSwitch
        self.log = log
    }

    /// The guard always begins with the switch off, whatever a previous run left behind.
    func start(now: Date = Date()) {
        sleepSwitch.set(on: false)
        log.write("started; switch off", now: now)
    }

    func stop(now: Date = Date()) {
        sleepSwitch.set(on: false)
        log.write("stopping; switch off", now: now)
    }

    func tick(now: Date = Date()) {
        let request = RequestReader.read(path: configuration.requestPath, ownerUID: configuration.ownerUID,
                                         now: now, timeout: configuration.limits.requestTimeout)
        if let reported = request.externalDisplay { externalDisplay = reported }
        let power = sensors.power()
        let readings = Readings(request: request, lidClosed: sensors.lidClosed(), externalDisplay: externalDisplay,
                                onCharger: power.onCharger, batteryPercent: power.batteryPercent,
                                heatLevel: sensors.heatLevel())

        let (next, actions) = GuardPolicy.step(state, readings, now: now, limits: configuration.limits)

        // The guard owns the switch: it sets it to what the state calls for on
        // every tick, which also repairs a failed command or an outside change.
        if sleepSwitch.isOn != next.switchOn { sleepSwitch.set(on: next.switchOn) }
        if actions.contains(.sleepNow) { sleepSwitch.sleepNow() }

        if next.phase != state.phase || next.reason != state.reason {
            // A run that ended on this tick explains a return to idle.
            let ended = next.lastRun != state.lastRun ? next.lastRun?.reason : nil
            log.write("\(state.phase.rawValue) -> \(next.phase.rawValue)"
                      + " reason=\((next.reason ?? ended)?.rawValue ?? "none")"
                      + " lid=\(readings.lidShut ? "shut" : "open")"
                      + " charger=\(readings.onCharger ? "on" : "off")"
                      + " battery=\(readings.batteryPercent)% heat=\(readings.heatLevel)", now: now)
        }
        if let previous = lastHeatLevel, previous != readings.heatLevel {
            log.write("heat \(previous) -> \(readings.heatLevel) lid=\(readings.lidShut ? "shut" : "open")"
                      + " charger=\(readings.onCharger ? "on" : "off")", now: now)
        }
        lastHeatLevel = readings.heatLevel
        state = next

        let status = StatusFile.encode(Status(state: next, readings: readings, now: now))
        do {
            try status.write(to: URL(fileURLWithPath: configuration.statusPath), options: .atomic)
            statusWriteFailed = false
        } catch {
            // The status file is for display. Failing to write it must not stop the guard.
            if !statusWriteFailed { log.write("cannot write status: \(error.localizedDescription)", now: now) }
            statusWriteFailed = true
        }
    }
}
```

Create `Sources/LidAwakeGuard/GuardMain.swift`:

```swift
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
```

Replace `Sources/LidAwakeGuard/main.swift` with:

```swift
GuardMain.run()
```

- [ ] **Step 5: Run the tests to see them pass**

Run: `make test`
Expected: PASS, ending with `Test run with 83 tests in 0 suites passed`.

- [ ] **Step 6: Dry run with simulated readings**

Run this block. It starts the guard without root, sends a hold and then a release with a simulated shut lid, and stops it:

```bash
swift build
D="$PWD/.build/dry"; rm -rf "$D"
.build/debug/lid-awake-guard --dry-run --run-dir "$D" --fake lid=shut,battery=80 &
GUARD=$!
sleep 1; echo "v1 hold 1" > "$D/request/hold"
sleep 6; echo "v1 release finished" > "$D/request/hold"
sleep 6; kill -TERM $GUARD; sleep 1
/usr/bin/plutil -extract lastRun.reason raw -o - "$D/status.json"
```

Expected, with different timestamps and paths:

```
… dry run; write requests to …/.build/dry/request/hold; status is at …/.build/dry/status.json
… dry run: would run pmset -a disablesleep 0
… started; switch off
… dry run: would run pmset -a disablesleep 1
… idle -> holding reason=none lid=shut charger=off battery=80% heat=0
… dry run: would run pmset -a disablesleep 0
… dry run: would run pmset sleepnow
… holding -> idle reason=finished lid=shut charger=off battery=80% heat=0
… dry run: would run pmset -a disablesleep 0
… stopping; switch off
finished
```

- [ ] **Step 7: Dry run with the real sensors**

```bash
D="$PWD/.build/dry"; rm -rf "$D"
.build/debug/lid-awake-guard --dry-run --run-dir "$D" > /dev/null &
GUARD=$!
sleep 2; cat "$D/status.json"; kill -TERM $GUARD
pmset -g batt | tail -1
```

Expected: `status.json` shows `"lidClosed" : false`, a `batteryPercent` equal to the percentage in the `pmset -g batt` line, an `onCharger` that matches whether the charger is plugged in, and a `heatLevel` from 0 to 3. If `batteryPercent` is 0 while `pmset` shows a charge, stop: the battery reading is broken and the guard would never hold.

Then check the guard refuses to run for real without root:

Run: `.build/debug/lid-awake-guard --uid 501; echo "exit=$?"`
Expected: `lid-awake-guard: must run as root, or with --dry-run` and `exit=77`.

- [ ] **Step 8: Commit and push**

```bash
git add Sources/LidAwakeGuard Tests/LidAwakeGuardTests
git commit -m "Add guard loop, sensors, switch and entry point

Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push
```

---

### Task 10: Install, uninstall and lid checks

**Files:**
- Create: `support/make-guard-plist.sh`
- Create: `tools/guard-lid-check.sh`
- Modify: `Makefile` (append)
- Modify: `docs/lid-test-results.md` (append)

**Interfaces:**
- Consumes: the `lid-awake-guard` executable from Task 9 and `make build` from Task 2.
- Produces: `make dry-run`, `make install-guard [GUARD_ARGS="…"]`, `make uninstall-guard`; `tools/guard-lid-check.sh hold|vanish <seconds>`.

- [ ] **Step 1: Write the launch-file generator**

Create `support/make-guard-plist.sh`:

```bash
#!/bin/bash
# Writes the guard's launch file.
#
#   support/make-guard-plist.sh <user id> <output file> [extra guard arguments...]
#
# The user id is the account whose requests the guard will accept. Extra
# arguments are passed to the guard as they are, e.g. --time-limit 120.
set -eu

if [ $# -lt 2 ]; then
  echo "usage: $0 <user id> <output file> [extra guard arguments...]" >&2
  exit 64
fi
USER_ID="$1"
OUTPUT="$2"
shift 2

case "$USER_ID" in
  ''|*[!0-9]*) echo "The user id must be a number, not '$USER_ID'." >&2; exit 64 ;;
esac
if [ "$USER_ID" = 0 ]; then
  echo "The user id is root's. Run make without sudo: it asks for the password itself." >&2
  exit 64
fi

LABEL=com.simonaoancea.lid-awake.guard
BUDDY=/usr/libexec/PlistBuddy

rm -f "$OUTPUT"
"$BUDDY" \
  -c "Add :Label string $LABEL" \
  -c "Add :ProgramArguments array" \
  -c "Add :ProgramArguments: string /Library/PrivilegedHelperTools/$LABEL" \
  -c "Add :ProgramArguments: string --uid" \
  -c "Add :ProgramArguments: string $USER_ID" \
  -c "Add :RunAtLoad bool true" \
  -c "Add :KeepAlive bool true" \
  -c "Add :StandardErrorPath string /var/log/lid-awake.err" \
  "$OUTPUT" >/dev/null
for argument in "$@"; do
  "$BUDDY" -c "Add :ProgramArguments: string $argument" "$OUTPUT"
done
/usr/bin/plutil -lint "$OUTPUT" >/dev/null
```

```bash
chmod +x support/make-guard-plist.sh
```

- [ ] **Step 2: Check the generator**

Run: `support/make-guard-plist.sh 501 .build/guard.plist --time-limit 120 && plutil -p .build/guard.plist`

Expected:

```
{
  "KeepAlive" => true
  "Label" => "com.simonaoancea.lid-awake.guard"
  "ProgramArguments" => [
    0 => "/Library/PrivilegedHelperTools/com.simonaoancea.lid-awake.guard"
    1 => "--uid"
    2 => "501"
    3 => "--time-limit"
    4 => "120"
  ]
  "RunAtLoad" => true
  "StandardErrorPath" => "/var/log/lid-awake.err"
}
```

Run: `support/make-guard-plist.sh 0 .build/x.plist; echo "exit=$?"`
Expected: `The user id is root's. Run make without sudo: it asks for the password itself.` and `exit=64`.

- [ ] **Step 3: Write the stand-in for the app**

Create `tools/guard-lid-check.sh`:

```bash
#!/bin/bash
# Stands in for the app while the installed guard is checked with the real lid
# (spec section 7).
#
#   tools/guard-lid-check.sh hold <seconds>     ask the guard to hold for that long, then release
#   tools/guard-lid-check.sh vanish <seconds>   ask for that long, then go silent without releasing
#
# Start it, shut the lid, wait, open the lid. It stops when the lid opens and
# reports how long the Mac was asleep and what the guard recorded.
set -u

usage() {
  echo "usage: $0 hold|vanish <seconds>" >&2
  exit 64
}
MODE="${1:-}"
ASK_FOR="${2:-}"
case "$MODE" in hold|vanish) ;; *) usage ;; esac
case "$ASK_FOR" in ''|*[!0-9]*) usage ;; esac

REQUEST="${LID_AWAKE_REQUEST:-/var/run/lid-awake/request/hold}"
STATUS="${LID_AWAKE_STATUS:-/var/run/lid-awake/status.json}"
GUARD_LOG="${LID_AWAKE_LOG:-/var/log/lid-awake.log}"
MAX="${LID_CHECK_MAX:-900}"

if [ ! -d "$(dirname "$REQUEST")" ]; then
  echo "The guard is not running: $(dirname "$REQUEST") does not exist." >&2
  exit 69
fi

lid_is_shut() {
  /usr/sbin/ioreg -r -k AppleClamshellState -d 1 | grep -q '"AppleClamshellState" = Yes'
}

LOG="$(mktemp -t guard-lid-check)"
start=$(date +%s)
last_request=0
stopped_asking=""
shut_at=""
opened_at=""
echo "Asking the guard to hold for ${ASK_FOR}s. Shut the lid now; open it when you want the report."
while :; do
  now=$(date +%s)
  if [ -z "$stopped_asking" ]; then
    if [ $((now - start)) -ge "$ASK_FOR" ]; then
      stopped_asking=$now
      if [ "$MODE" = hold ]; then echo "v1 release finished" > "$REQUEST"; fi
      echo "$now stopped-asking" >> "$LOG"
    elif [ $((now - last_request)) -ge 5 ]; then
      echo "v1 hold 1" > "$REQUEST"
      last_request=$now
    fi
  fi
  if lid_is_shut; then lid=shut; else lid=open; fi
  echo "$now $lid" >> "$LOG"
  if [ "$lid" = shut ] && [ -z "$shut_at" ]; then shut_at=$now; fi
  if [ -n "$shut_at" ] && [ "$lid" = open ]; then opened_at=$now; break; fi
  if [ $((now - start)) -ge "$MAX" ]; then break; fi
  sleep 1
done
if [ -z "$stopped_asking" ] && [ "$MODE" = hold ]; then echo "v1 release finished" > "$REQUEST"; fi

echo
read -r gap gap_start <<<"$(awk '$2 == "shut" || $2 == "open" { if (seen && $1 - prev > max) { max = $1 - prev; at = prev } prev = $1; seen = 1 }
                               END { print max + 0, at + 0 }' "$LOG")"
if [ -z "$shut_at" ]; then
  echo "The lid was never shut."
else
  echo "Lid shut ${shut_at:+$((shut_at - start))}s after the start, for $(( ${opened_at:-$now} - shut_at ))s."
fi
if [ -n "$stopped_asking" ]; then
  echo "Stopped asking $((stopped_asking - start))s after the start ($MODE)."
else
  echo "Was still asking when the check ended."
fi
if [ "$gap" -gt 10 ]; then
  echo "The Mac was asleep for ${gap}s, starting $((gap_start - start))s after the start."
else
  echo "The Mac did not sleep (longest silence ${gap}s)."
fi
echo
echo "Guard status:"
/usr/bin/plutil -extract lastRun json -o - "$STATUS" 2>/dev/null || echo "(no last run recorded)"
echo
echo
echo "Guard log, last lines:"
tail -n 8 "$GUARD_LOG" 2>/dev/null || echo "(no log at $GUARD_LOG)"
echo "Check log: $LOG"
```

```bash
chmod +x tools/guard-lid-check.sh
```

- [ ] **Step 4: Add the install targets**

Append to `Makefile` (recipe lines start with a tab):

```make
# --- the guard (root) --------------------------------------------------------

LABEL := com.simonaoancea.lid-awake.guard
GUARD_BIN := /Library/PrivilegedHelperTools/$(LABEL)
GUARD_PLIST := /Library/LaunchDaemons/$(LABEL).plist
# Extra guard arguments for a test install, e.g. make install-guard GUARD_ARGS="--time-limit 120"
GUARD_ARGS ?=

.PHONY: dry-run install-guard uninstall-guard

dry-run:
	swift run lid-awake-guard --dry-run $(GUARD_ARGS)

# Run this as yourself. It asks for your password once, for the root-owned parts.
install-guard: build
	support/make-guard-plist.sh $$(id -u) .build/guard.plist $(GUARD_ARGS)
	sudo install -d -o root -g wheel -m 0755 /Library/PrivilegedHelperTools
	sudo install -o root -g wheel -m 0755 .build/release/lid-awake-guard $(GUARD_BIN)
	sudo install -o root -g wheel -m 0644 .build/guard.plist $(GUARD_PLIST)
	-sudo launchctl bootout system/$(LABEL) 2>/dev/null
	sleep 1
	sudo launchctl bootstrap system $(GUARD_PLIST)
	sleep 6
	cat /var/run/lid-awake/status.json

uninstall-guard:
	-sudo launchctl bootout system/$(LABEL) 2>/dev/null
	sudo /usr/bin/pmset -a disablesleep 0
	sudo rm -f $(GUARD_BIN) $(GUARD_PLIST) /var/log/lid-awake.log /var/log/lid-awake.log.1 /var/log/lid-awake.err
	sudo rm -rf /var/run/lid-awake
```

- [ ] **Step 5: Check the stand-in against a dry-run guard**

```bash
D="$PWD/.build/dry"; rm -rf "$D"
.build/debug/lid-awake-guard --dry-run --run-dir "$D" > "$D.out" 2>&1 &
GUARD=$!
sleep 1
LID_AWAKE_REQUEST="$D/request/hold" LID_AWAKE_STATUS="$D/status.json" LID_AWAKE_LOG="$D.out" LID_CHECK_MAX=9 tools/guard-lid-check.sh hold 5
kill -TERM $GUARD
```

Expected, with the lid left open:

```
Asking the guard to hold for 5s. Shut the lid now; open it when you want the report.

The lid was never shut.
Stopped asking 5s after the start (hold).
The Mac did not sleep (longest silence 1s).

Guard status:
(no last run recorded)


Guard log, last lines:
… dry run; write requests to …
… dry run: would run pmset -a disablesleep 0
… started; switch off
… dry run: would run pmset -a disablesleep 1
… idle -> holding reason=none lid=open charger=off battery=…% heat=0
Check log: /var/folders/…/guard-lid-check.XXXXXXXXXX
```

Run: `make -n install-guard`
Expected: the commands are printed, not run, and the `support/make-guard-plist.sh` line has no extra arguments.

- [ ] **Step 6: Commit and push**

```bash
git add support/make-guard-plist.sh tools/guard-lid-check.sh Makefile
git commit -m "Add guard install, uninstall and lid check script

Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push
```

- [ ] **Step 7: OWNER installs the guard**

In her own Terminal window, as herself, not with `sudo`:

```bash
cd ~/Projects/lid-awake
make install-guard
```

Expected: it asks for her password once and ends by printing `status.json` with `"phase" : "idle"` and `"switchOn" : false`.

The agent then checks, without root:

Run: `cat /var/run/lid-awake/status.json; ls -ld /var/run/lid-awake /var/run/lid-awake/request; ls -l /Library/PrivilegedHelperTools/com.simonaoancea.lid-awake.guard; tail -3 /var/log/lid-awake.log; pmset -g | grep -i sleepdisabled || echo "switch off"`

Expected: `/var/run/lid-awake` is owned by `root`, `request` is owned by the owner's account, the guard binary is `-rwxr-xr-x root wheel`, the log ends with `started; switch off`, and the last line is `switch off` or `SleepDisabled 0`.

- [ ] **Step 8: OWNER runs the four lid checks**

On battery, no external display. One at a time, in her Terminal window. After each, she copies everything the script printed after the blank line.

**Check A, normal finish.** Run `tools/guard-lid-check.sh hold 60`, shut the lid at once, wait two minutes, open it.
Pass when: the report says the Mac was asleep, starting 60 to 70 seconds after the start; "Guard status" shows `"reason":"finished"`; the guard log shows `idle -> holding` and `holding -> idle reason=finished lid=shut`.

**Check B, held awake.** Run `tools/guard-lid-check.sh hold 300`, shut the lid at once, wait two minutes, open it.
Pass when: the report says `The Mac did not sleep`; "Guard status" shows `"reason":"lidOpened"`.

**Check C, app gone.** Run `tools/guard-lid-check.sh vanish 30`, shut the lid at once, wait two minutes, open it.
Pass when: the report says the Mac was asleep, starting 55 to 70 seconds after the start (30 seconds of asking, the 30-second timeout, one tick); "Guard status" shows `"reason":"toolProblem"`.

**Check D, safety stop and latch.** She reinstalls with a short time limit, runs the check, and restores the defaults:

```bash
make install-guard GUARD_ARGS="--time-limit 60"
tools/guard-lid-check.sh hold 300
make install-guard
```

During the check she shuts the lid at once, waits two minutes, opens it.
Pass when: the report says the Mac was asleep, starting 75 to 95 seconds after the start (the 60-second limit, the 15-second notice, one tick, and the moment it took to shut the lid); "Guard status" shows `"reason":"timeLimit"`; the guard log shows `holding -> notice reason=timeLimit` followed by `notice -> stopped reason=timeLimit`, and after the lid opened, `stopped -> holding` or `stopped -> idle`.

- [ ] **Step 9: Record the results**

Append to `docs/lid-test-results.md`, replacing each quoted cell with what the script reported for that check and `pass` or `fail` by the criteria in Step 8:

```markdown

## Task 10: the installed guard

| Check | Reported | Result |
|---|---|---|
| A, normal finish | "asleep for …, starting … after the start; reason …" | pass or fail |
| B, held awake | "did not sleep; reason …" | pass or fail |
| C, app gone | "asleep for …, starting … after the start; reason …" | pass or fail |
| D, safety stop and latch | "asleep for …, starting … after the start; reason …" | pass or fail |
```

If any check fails, stop and report it to the owner with the guard log lines. Do not go on to Task 11.

- [ ] **Step 10: OWNER checks uninstall, then installs again**

```bash
make uninstall-guard
ls /Library/LaunchDaemons/com.simonaoancea.lid-awake.guard.plist /Library/PrivilegedHelperTools/com.simonaoancea.lid-awake.guard /var/run/lid-awake
pmset -g | grep -i sleepdisabled || echo "switch off"
make install-guard
```

Expected: `ls` reports all three paths as missing, the switch line is `switch off` or `SleepDisabled 0`, and the second install ends with `"phase" : "idle"`.

- [ ] **Step 11: Commit and push**

```bash
git add docs/lid-test-results.md
git commit -m "Record lid checks of the installed guard

Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push
```

---

### Task 11: Heat log and README

Spec section 7, "Heat log". This measures how the macOS heat level behaves with the lid shut under load, on a desk, so the owner can decide whether the heat rules keep their defaults.

**Files:**
- Modify: `docs/lid-test-results.md` (append)
- Modify: `README.md` (replace the whole file)

**Interfaces:**
- Consumes: the installed guard and `tools/guard-lid-check.sh` from Task 10.
- Produces: the heat findings in `docs/lid-test-results.md`.

- [ ] **Step 1: OWNER runs the load test on battery**

On a desk, not in a bag. On battery, no external display. In her Terminal window:

```bash
cd ~/Projects/lid-awake
for i in $(seq "$(sysctl -n hw.ncpu)"); do yes > /dev/null & done
tools/guard-lid-check.sh hold 600
```

She shuts the lid at once, waits ten minutes, opens it, then stops the load:

```bash
killall yes
grep -E 'heat|->' /var/log/lid-awake.log | tail -20
```

The guard is expected to stop the run early if the heat level stays at 1 or above for 180 seconds. That is the rule working, and the time it happened is the measurement.

- [ ] **Step 2: OWNER runs the load test on the charger**

She plugs in the charger and repeats Step 1 exactly.

- [ ] **Step 3: Record the results**

Append to `docs/lid-test-results.md`, replacing each quoted cell with the values read from the `grep` output of that run:

```markdown

## Task 11: heat under load, lid shut, on a desk

| Power | Highest heat level | Seconds from lid shut to the first level 1 | How the run ended |
|---|---|---|---|
| Battery | "0 to 3" | "seconds, or never" | "the reason in the guard log" |
| Charger | "0 to 3" | "seconds, or never" | "the reason in the guard log" |
```

- [ ] **Step 4: Report to the owner**

Tell the owner the two rows and which of these applies. The defaults do not change in this plan; changing them is her decision.

| What was measured | What it means |
|---|---|
| The level stayed 0 in both runs | The heat rules never fire under full load on a desk. They are untested against real heat; the time limit and battery floor are what protect a bag. |
| The level reached 1 on battery and the run ended with `tooWarm` | The on-battery rule works as designed. The time to the first level 1 shows how soon heavy work in a bag would be stopped. |
| The level reached 2 on the charger | Heavy work on a desk with the lid shut gets stopped by the heat rule. She may want that, or may want the on-charger rule relaxed. |

- [ ] **Step 5: Update the README**

Replace `README.md` with:

```markdown
# lid-awake

A menu bar app that stops your MacBook sleeping when you close the lid, for as
long as Claude Code is still working. When the work is done, the battery is
low or the Mac gets warm, it lets the Mac sleep.

**Status: the guard works; the app is not built yet.** The guard is the small
root service that holds the lid-sleep switch and enforces the limits. Until the
app exists nothing asks it to hold the Mac awake, so installing it changes
nothing by itself.

## What is here

- `Sources/LidAwakeCore`: the decision rules, with tests.
- `Sources/LidAwakeGuard`: the root guard.
- `tools/`: scripts that measure what the lid does on a Mac.
- `docs/superpowers/specs/`: the design.
- `docs/lid-test-results.md`: what was measured on the Mac this was built on.

## Build and test

Needs the Swift command line tools (`xcode-select --install`). No Xcode.

    make test
    make build

## Install the guard

    make install-guard      # asks for your password once
    make uninstall-guard    # removes it and turns the switch off

Run both as yourself, not with `sudo`.

## License

MIT. See [LICENSE](LICENSE).
```

- [ ] **Step 6: Commit and push**

```bash
git add docs/lid-test-results.md README.md
git commit -m "Record heat log and update README for the guard

Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>"
git push
```

---

## After this plan

The guard is installed and proven with hand-written requests. Nothing writes requests on its own yet, so the Mac behaves as before until the app exists. The next plan covers the menu bar app, the lid-open summary, the sounds and the iMessage (spec build steps 4 to 7).
