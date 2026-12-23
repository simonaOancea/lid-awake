# lid-awake: design

Date: 2026-12-22
Status: design approved in conversation, section by section. This file is the written version for review. On 23 Dec 2026 sections 4.3, 4.4, 5.1 to 5.4 and 9 were brought in line with the app plan; those sentences are marked "(app plan)" and are the author's additions.

## 1. Purpose

lid-awake keeps a MacBook awake with the lid shut while a Claude Code session is working, and lets it sleep as soon as the work stops or a safety limit is reached.

It is built for one person's MacBook (Apple silicon, developed and tested on macOS 27). It has to serve two situations:

- **Bag:** lid shut, on battery, laptop packed away. Heat and battery drain are the dangers.
- **Desk:** lid shut on a table, with or without the charger, owner away.

It succeeds when:

1. Closing the lid while a session is working does not stop the work.
2. About one minute after the last session stops working, the Mac sleeps.
3. The Mac is never held awake past a safety limit, including when the menu bar app crashes or hangs.
4. On opening the lid, the owner can tell what happened while it was shut.

## 2. Terms

- **The switch:** the system setting that stops the Mac sleeping when the lid closes. Changing it needs root.
- **Working session:** a Claude Code session that is running a turn. A session waiting at the prompt is not working.
- **Request:** the app's standing ask to the guard to keep the switch on.
- **Lid-shut run:** the period from the lid closing to the Mac sleeping or the lid opening.

## 3. Behaviour

### 3.1 When the switch is on

The switch is on while the mode is On and at least one session is working, whether the lid is open or shut. It has to be on before the lid closes, because once the lid closes the Mac starts sleeping at once.

With the lid open this has one visible effect: Sleep in the Apple menu is unavailable while a session is working.

When the last session stops working, the app keeps the request alive for a further 60 seconds (the grace period) and then releases it. If a session starts working again inside the grace period, the release is cancelled.

**A hold never starts with the lid already shut** (owner's decision, 23 Dec 2026). The Mac is kept awake only if a session was already working when the lid was shut. Once the Mac has gone to sleep it stays asleep until the lid is opened, even if a session gets new work during one of macOS's background wakes. The decision followed a real case that morning: the lid had been shut for 34 minutes with nothing working, macOS woke the Mac for maintenance, a session picked up a finished background task, and the Mac was held awake for 100 seconds.

### 3.2 Safety stops

The guard enforces these. They apply while the lid is shut, except the battery rule, which applies in any lid state.

While an external display is in use the Mac is being used as a desktop, and the guard treats the lid as open. Without this, the time rule would put the Mac to sleep two hours into a working day at a monitor. The app reports the display state in each request, and the guard keeps the last state it was told, so an app that dies at a desk does not get the Mac put to sleep. While that is so the menu says that the time and heat limits are off, and the app's log records what macOS listed as displays each time the list changes. (app plan)

| Rule | Condition | Default |
|---|---|---|
| Battery | On battery and charge at or below the floor | 20% |
| Heat, any power | macOS heat level at or above 2 (of 0–3) | immediate |
| Heat, on battery | macOS heat level at or above 1 continuously for the window; the window starts no earlier than the lid closing | 180 s |
| Time | Lid shut for longer than the limit | 2 hours |
| App silent | No fresh request for longer than the timeout | 30 s |

When a battery, heat or time stop fires with the lid shut:

1. The guard enters a 15-second notice period. The switch stays on so the app can play the stop sound and send the message.
2. The guard turns the switch off and tells the Mac to sleep.
3. The guard stays stopped until the lid opens (the latch). It does not turn the switch back on if the battery or heat level moves back across its limit.

If the lid opens during the notice period, the stop is cancelled.

Telling the Mac to sleep can fail or be refused, so the guard treats the sleep as owed. While the lid stays shut and the Mac is still awake, it asks again on every tick. The debt ends when the Mac has slept, when the lid opens, or when the guard holds again. Nothing is owed unless the guard itself ended a lid-shut run, so a Mac that is simply used with its lid shut is never put to sleep.

When the battery rule applies with the lid open, the guard simply keeps the switch off and reports why. There is no notice period and no latch.

When the app goes silent, the guard turns the switch off at once and, if the lid is shut, tells the Mac to sleep. There is no notice period, because there is no app to notify.

### 3.3 Stop reasons

Every lid-shut run ends with one reason:

| Reason | Decided by | Meaning |
|---|---|---|
| Finished | app | No session is working and none is waiting for an answer |
| Waiting for your answer | app | No session is working and at least one is waiting on a permission prompt or question |
| Too warm | guard | A heat rule fired |
| Battery low | guard | The battery rule fired |
| Time limit | guard | The time rule fired |
| Tool problem | guard | The app went silent |
| Lid opened | guard | The owner opened the lid while the Mac was still held awake |

### 3.4 Controls

The menu has two modes, On and Off. In Off the app sends no request and the Mac behaves as if lid-awake were not installed.

The limits in 3.2 are start-up arguments of the guard, set in its root-owned launch file. There is no settings screen for them.

## 4. Architecture

```
Claude Code sessions ──> App (runs as the user) ──request, every 5 s──> Guard (root) ──> the switch
                              ▲                                            │
                              └──────────────── status file ───────────────┘
```

Three units, in one Swift package:

| Unit | Kind | Runs as | Job |
|---|---|---|---|
| `LidAwakeCore` | library | n/a | Decision rules and data formats. No system calls. |
| `lid-awake-guard` | executable | root, launched by macOS at boot | Owns the switch and enforces the safety stops. |
| `lid-awake` | menu bar app | the user, launched at login | Detects working sessions, sends the request, reports. |

### 4.1 Core

`LidAwakeCore` holds everything that can be tested without a Mac's hardware:

- **Guard policy:** a pure function from (previous guard state, readings, time) to (next guard state, actions). Readings are the request, lid state, charger state, battery percentage and heat level. Actions are "switch on", "switch off" and "sleep now".
- **Session rules:** a pure function from (session records, process list) to the list of working sessions and the list of waiting sessions.
- **Formats:** reading and writing the request line and the status file.
- **Wording:** the summary and message texts, built from a run record.

### 4.2 Guard

The guard is a loop with a 5-second tick. Each tick it reads the inputs, calls the guard policy, carries out the actions and writes the status file.

Guard states:

| State | Switch | Leaves when |
|---|---|---|
| `idle` | off | A fresh "hold" request arrives and the battery rule allows it |
| `holding` | on | The request is released or goes stale, or a safety stop fires |
| `notice` | on | 15 seconds pass, or the lid opens |
| `stopped` | off | The lid opens |

Fixed behaviour:

- On start it turns the switch off, then begins in `idle`.
- On a termination signal it turns the switch off and exits.
- macOS restarts it if it exits unexpectedly.
- On every tick it sets the switch to what its state calls for. This repairs a failed command or a change made by something else.
- It never turns the switch on when it cannot read the battery or the lid. With an unreadable lid it also never tells the Mac to sleep.
- It never accepts simulated readings. Those exist only in dry-run mode (section 7).

System mechanisms, each to be confirmed on the target Mac in build step 1:

| Need | Mechanism |
|---|---|
| Switch on / off | `/usr/bin/pmset -a disablesleep 1` / `0` |
| Sleep now | `/usr/bin/pmset sleepnow` |
| Lid state | `AppleClamshellState` on `IOPMrootDomain` in the I/O registry |
| External display in use | Reported by the app in its request (`ext`); the guard keeps the last reported state |
| Battery and charger | IOKit power sources |
| Heat level | `ProcessInfo.thermalState` (0 nominal, 1 fair, 2 serious, 3 critical) |

### 4.3 App

- **Detector.** Every 5 seconds it reads `~/.claude/sessions/*.json` and the process list and applies the session rules:
  - A session is **working** when its record's process is alive and its `status` is `busy`.
  - A session is **waiting** when its process is alive and its `status` is `waiting`.
  - When a record has no `status` field (an older Claude Code), the session is working when its process has a live `caffeinate` child.
  - A record whose process is gone, or whose process start time does not match the record, is ignored. The start is compared with the record's `procStart`; when that cannot be read, the process must have started no later than the session did. (app plan)
  - A record that cannot be read for a moment keeps its last value for 15 seconds, so a file caught half-written does not look like the end of the work. (app plan)
  - A session that has been `busy` for more than 10 minutes with no `caffeinate` child is logged as a disagreement. This does not change the decision.
- **Requester.** While the mode is On and a session is working, or the grace period is running, it rewrites the request every 5 seconds. A new hold starts only when the guard's status says the lid is open (or closed at an external display), or says the guard is already holding, which is the case after the app was restarted. The status must have been written after the last silence of more than 3 seconds between the app's one-second ticks, because the Mac may have slept through that silence. Without a believable status nothing is asked. Work that is refused is logged once (section 3.1). Otherwise it writes a release once. Switching to Off, or quitting, writes `release off` once. Every write goes to a second file that is renamed over the request. (app plan)
- **Reporter.** The menu bar state, the lid-open summary, the sounds and the iMessage (section 5). The app takes the lid state from the guard's status file. A status older than 20 seconds means the guard is not running: the menu says so, and nothing is played or sent. (app plan)
- **Restart.** macOS restarts the app if it crashes, so a crash normally heals itself before the guard's 30-second timeout. A second copy of the app exits at once. (app plan)

### 4.4 Files

| Path | Owner | Written by | Content |
|---|---|---|---|
| `/var/run/lid-awake/request/hold` | the user | app | One line: `v1 hold <count> [ext]` or `v1 release <reason> [ext]`; `ext` means an external display is in use |
| `/var/run/lid-awake/status.json` | root | guard | Current state and the last run record |
| `/var/log/lid-awake.log` | root | guard | One line per state change, capped at 1 MB |
| `~/Library/Logs/lid-awake.log` | the user | app | One line per change of what the app asks for, per sound other than the tick, per message and per summary; capped at 1 MB (app plan) |

The guard creates `/var/run/lid-awake/` (root-owned) and the `request/` folder inside it (owned by the user) each time it starts.

The request is fresh when the file was modified within the last 30 seconds by the guard's clock, and not in the future. The guard reads at most 128 bytes, refuses symbolic links, and requires a regular file owned by the configured user. Anything it cannot parse counts as no request. One unreadable moment is not silence: when a read fails, the last valid hold stands until 30 seconds after the app wrote it.

The status file holds: state, switch on/off, current reason, lid state and time of closing, charger state, battery percentage, heat level, end of the notice period, and the last run record (lid shut at, ended at, reason, battery at both ends). The guard writes it by replacing the file in one step.

App preferences (mode, sounds on/off, message on/off, recipient, last summary shown) live in the user's defaults under `com.simonaoancea.lid-awake`.

### 4.5 Limits of this structure

- **Who can ask.** The request is a file the user's account writes, so any program running as that user can ask the guard to keep the Mac awake. The safety stops still apply, so the worst case is one lid-shut run of two hours. A program that also claims an external display switches off the lid-shut rules, and then only the battery rule stops it.
- **A hung guard.** If the guard freezes without exiting while the switch is on, nothing else turns the switch off. The loop is short and has no network or user input, so no second watchdog is included.
- **Session records are not a public interface.** `~/.claude/sessions/` is Claude Code's own bookkeeping and can change in any release. The session rules are isolated in the core so a format change is a small fix, and unknown `status` values count as not working.

## 5. What the owner sees, hears and receives

### 5.1 Menu bar

| State | Icon |
|---|---|
| Off | dim |
| On, nothing working | plain |
| Holding the Mac awake | filled, with the number of working sessions |
| Stopped by a safety rule | warning, until the menu is opened |

```
● Awake: 2 sessions working
  ───────────────────────────────
  ✓ On
    Off
  ───────────────────────────────
  ✓ Sounds
  ✓ Message my phone
    Message recipient…
    Send a test message
  ───────────────────────────────
  Last lid-shut run: 43 min, Claude finished 14:10
  Show log
  Quit
```

The icon is the system's cup-and-saucer symbol: outline when nothing is working, dimmed when Off, filled while holding. After a safety stop it is a warning triangle until the menu is opened. The same triangle shows while the guard is not running or the battery rule blocks a hold. (app plan)

### 5.2 Summary on opening the lid

A small panel under the icon, shown when the lid opens after a lid-shut run and kept until clicked. If macOS closes it while rearranging the menu bar after a wake, the app shows it again (app plan):

```
Lid shut 13:28 – 14:11. Awake 43 min.
Claude finished at 14:10. Battery 78% → 71%.
```
```
Lid shut 13:28 – 14:02. Awake 34 min.
Stopped: too warm. 1 session was still working.
```

The same line stays in the menu as "Last lid-shut run".

### 5.3 Sounds

Sounds play only while the lid is shut and "Sounds" is ticked. They are generated in code; the project ships no audio files.

| Event | Sound |
|---|---|
| Still holding | a soft tick every 10 seconds; the first as soon as the guard reports holding with the lid shut (app plan) |
| Finished, or waiting for an answer | one short falling tone, at the start of the grace period |
| Safety stop | three sharper beeps, at the start of the notice period |

They play through the current output device at the current volume. A muted Mac stays silent. lid-awake never changes the volume or the output device.

### 5.4 iMessage

One message per stop, sent only when the lid is shut and "Message my phone" is ticked:

```
lid-awake: Claude finished at 14:10 after 43 min. Mac is going to sleep. Battery 71%.
lid-awake: Claude is waiting for your answer in nothing-threw. Mac sleeps in 1 min.
lid-awake: stopped at 14:02, too warm. 1 session was still working.
```

- Finished and waiting messages are sent at the start of the grace period. Safety-stop messages are sent at the start of the notice period.
- The app hands the text to the Messages app with AppleScript and waits up to 20 seconds for the hand-off. It cannot confirm delivery.
- With no network the message is not retried later. The lid-open summary carries the same information.
- There is no message for "tool problem", because the app is the part that failed.
- Setup: the recipient is entered once in the app, under "Message my phone". "Send a test message" sends one text at once, so that macOS asks for its permission at the desk and not with the lid shut (app plan). macOS asks once for permission to control Messages, and asks again after each rebuild, because the app is signed locally without a developer identity.

## 6. Install and uninstall

Built from source with the Swift command line tools. No Xcode, no downloaded binaries.

`make install`:

1. Builds the three units and assembles `lid-awake.app`.
2. Copies the app to `~/Applications/` and registers a login item in `~/Library/LaunchAgents/`.
3. With `sudo`: copies the guard to `/Library/PrivilegedHelperTools/` and its launch file to `/Library/LaunchDaemons/`, both owned by root and not writable by the user, then starts it. The launch file records the installing user's id and the limits from 3.2.

The owner runs this step, because it asks for their password.

`make uninstall` stops both parts, removes every file listed above and turns the switch off.

## 7. Testing

- **Unit tests** (`make test`) cover the guard policy (every row of 3.2, the notice period, the latch, start-up and shutdown), the session rules against sample session records, the two file formats and the wording. The Makefile passes the test framework's location explicitly, because the command line tools do not put it on the default path.
- **Dry-run guard.** `lid-awake-guard --dry-run` runs as the user, uses a temporary folder in place of `/var/run/lid-awake/`, prints its actions without changing the switch, and accepts simulated readings (battery, heat, lid, charger). This tests the app and the guard together without root.
- **Lid tests with the owner.** Only a person can close the lid.
  1. Normal finish: start a task, shut the lid, open it after the task ends, check the summary and the log.
  2. App crash with the lid shut: kill the app's process. macOS restarts it, and the log must show the Mac was held awake throughout.
  3. App gone with the lid shut: stop the app so that it is not restarted. The Mac must sleep within about 35 seconds (the 30-second timeout plus one tick), checked from the log's timestamps.
  4. Safety stop end to end: install with the time limit set to two minutes, shut the lid during a longer task, check the beeps, the message, the sleep, the latch and the summary. Then reinstall with the default limits.
- **Heat log.** Ten minutes of heavy load with the lid shut on a desk, on battery and then on the charger. The logged heat levels decide whether the heat rules in 3.2 keep their defaults. (23 Dec 2026: the owner dropped the run on the charger; the run on battery is in `docs/lid-test-results.md`.)

## 8. Build order

Each step ends with something that works and is committed and pushed.

1. **Lid test by hand.** Turn the switch on from a terminal, log a timestamp every second, shut the lid for two minutes on battery, and check the log has no gap. Do the same for "sleep now" with the lid shut. If the switch does not hold this Mac awake, stop and redesign.
2. **Core** with unit tests.
3. **Guard**, dry-run mode, install and uninstall. Lid test with a hand-written request.
4. **App:** detector, requester, menu. This step also records which `status` values Claude Code writes during a long tool call and during a permission prompt.
5. **Summary** on opening the lid.
6. **Sounds.**
7. **iMessage.**

## 9. Risks and open points

- **Lid behaviour is unverified.** On the target Mac the I/O registry reported that closing the lid would not cause sleep, on battery with no external display, for a reason not yet understood. Build step 1 settles what actually happens.
- **The heat level is coarse.** macOS gives four steps, not a temperature, and this Mac exposes no battery temperature to an ordinary process. How the level behaves inside a bag is unknown. The strict on-battery rule, the time limit and the heat log exist because of this.
- **Status values.** Claude Code 2.1.322 writes `busy`, `idle` and `waiting`. The first two were observed on the target Mac. `waiting`, with a `waitingFor` field, was read from the program's own text and is checked live in the app plan's lid check A. If it turns out to be something else, a waiting session is reported as "finished" until the rule is corrected. (app plan)
- **Long tool calls.** Checked while the app plan was executed; `docs/lid-test-results.md` says what was seen. (app plan)
- **The display state comes from the app.** The guard runs outside the user's desktop session and has no reliable way to see displays, so it trusts what the app reports. A wrong report of an external display switches off the lid-shut rules; the battery rule still applies.
- **Whether "sleep now" is needed.** The lid test measures both turning the switch off alone and turning it off followed by "sleep now". If the Mac sleeps by itself once the switch is off, the guard's "sleep now" is redundant and can be removed later.

## 10. Out of scope

- An always-awake mode and an awake-on-charger mode.
- Starting or managing Claude Code remote-control servers.
- Changing the volume or the output device.
- Reading temperature sensors directly.
- A settings screen for the limits.
- Prebuilt releases, an installer script or support for other people's Macs.
