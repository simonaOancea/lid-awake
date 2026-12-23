# Lid test results

Measured on the target Mac, on battery, no external display.

## Task 1: what the lid does

| Run | Printed by `tools/lid-test.sh` |
|---|---|
| baseline | "Lid shut for 276s. Longest silence in the log: 270s." / "AS EXPECTED: without the switch, this Mac sleeps when the lid shuts." |
| hold | "Lid shut for 101s. Longest silence in the log: 2s." / "PASS: the switch kept this Mac awake with the lid shut." |
| release | "Lid shut for 86s. Longest silence in the log: 2s." / "NO SLEEP: the Mac stayed awake after the switch was turned off." |
| sleepnow | "Lid shut for 234s. Longest silence in the log: 198s." / "PASS: the Mac slept 6s after the switch was turned off." |

Decision: go on.

## Task 10: the installed guard

| Check | Reported | Result |
|---|---|---|
| A, normal finish | "asleep for 193s, starting 66s after the start; reason finished" | pass |
| B, held awake | not run | skipped: check A already shows the guard holding for its first minute |
| C, app gone | "asleep for 71s, starting 59s after the start; reason toolProblem" | pass |
| D, safety stop and latch | "asleep for 11s, starting 91s after the start; reason timeLimit" | pass for the stop; the latch release was not observed |

Check D ran with `--time-limit 60`. The guard log showed `holding -> notice reason=timeLimit` 65 seconds after it began holding and `notice -> stopped reason=timeLimit` 20 seconds later, and the Mac was asleep 91 seconds after the start. What the latch does when the lid opens was not captured: the report was printed before the guard's next tick, and the uninstall that followed removed the log. That behaviour is covered by the unit tests only.

Uninstall: `make uninstall-guard` removed the launch file, the guard binary and `/var/run/lid-awake`, and turned the switch off. `make install-guard` then installed the guard again with the default limits.

## Task 11: heat under load, lid shut, on a desk

Not measured yet. The two ten-minute runs were moved to the end of the app plan, before the tool is first used in a bag. Until the app exists nothing asks the guard to hold the Mac awake, so the heat rules cannot matter yet.

## After the review fixes

The guard was reinstalled with the two review fixes and checked once more with `tools/guard-lid-check.sh hold 60`.

| What | Observed |
|---|---|
| Report | "Lid shut 3s after the start, for 194s. The Mac was asleep for 126s, starting 71s after the start." Reason `finished`. |
| Guard log | `holding -> idle reason=finished lid=shut` at 20:31:14Z, then `still awake with the lid shut; asking for sleep again` at 20:31:19Z. |
| Power log | Sleep at 22:31:19 local time, at the guard's second request. Wake at 22:33:27 when the lid opened. No sleep after that. |
| Lid opening seen by the guard | The same guard process that logged `lid=shut` reported `"lidClosed" : false` after the lid was opened. |

## App plan: what was checked without the lid

Checked on 23 Dec 2026 with Claude Code 2.1.322.

| What | Observed |
|---|---|
| Status values | `busy` and `idle` seen in `~/.claude/sessions/*.json`. `waiting`, with a `waitingFor` field, read from the program's own text; not seen live at this point. |
| A long tool call | The session's record stayed `busy`, with `statusUpdatedAt` unchanged, through a 12-second tool call. |
| A long stretch of work | A sampler read one working session's record five times a second. It stayed `busy` for 602 s without a break, with `statusUpdatedAt` unchanged, through more than forty tool calls, one of them 100 s long, and through a background task reporting back. It never dropped to `idle` inside the stretch, so the app needs no rule against a momentary drop. |
| `caffeinate` | A working session had one `caffeinate -i -t 300` child. |
| Process start | The record's `procStart` is `ps -o lstart=` in the C locale and UTC, e.g. `Wed Dec 23 06:37:07 2026`. |
| Dry run together | `tools/dry-run-together.sh` printed seven `ok` lines and `PASS`: the guard held, the app released 60 s after the made-up session ended, the guard ended the run as `finished` and asked for sleep, and the summary appeared when the lid was reported open. |
| Menu and panel | Photographed in a dry run: the icon, the menu with all its items, and the two-line summary panel under the icon. |
| Installed app | `make install-app` needed no password. The app's log said `idle -> asking working=1`; one second later the guard's said `idle -> holding reason=none lid=open`, and `pmset -g` showed `SleepDisabled 1`. |
| App killed, lid open | `pkill -9 -x lid-awake`: a new process 12 s later, a second `started` line in the app's log, no `toolProblem` in the guard's, the guard still `holding`. |
| Reinstall while working | The old copy logged `quitting; request released`; the guard went `holding -> idle` and, five seconds later, `idle -> holding` for the new copy. |

## Real use: the Mac woke itself with the lid shut (23 Dec 2026)

Seen in the logs, not staged. It led to the rule "a hold never starts with the lid already shut" (spec 3.1).

| Time | What happened |
| --- | --- |
| 10:00:23 | The lid was shut with no session working. Power log: `Clamshell Sleep`. |
| 10:00 to 10:34 | Three `DarkWake` entries of 2 to 6 seconds each (`rtc/Maintenance`, `rtc/SleepService`). |
| 10:34:01 | Another `DarkWake`. A session picked up a finished background task. App: `idle -> asking working=1`. |
| 10:34:06 | Guard: `idle -> holding reason=none lid=shut`. Power log: a `DarkWake` lasting 100 seconds. |
| 10:34:41 | App: `sound: finished`, `asking -> grace working=0 waiting=0 lid=shut`. |
| 10:35:46 | Guard: `holding -> idle reason=finished lid=shut`. Power log: `Software Sleep`. |
| 10:37:13 | The lid was opened. The panel said `Lid shut 10:00 – 10:35. Awake 35 min.`, which was wrong: the Mac had been held awake for 100 seconds. |

After the change, the same case in `tools/dry-run-together.sh`: a second made-up session starts with the lid already shut, the app logs `not holding: work began with the lid already shut working=1`, and the guard logs no second `idle -> holding`. The script printed ten `ok` lines and `PASS`. With the rule in place the lid-shut time and the awake time are the same again, so the panel's wording stands. Not yet seen on a real lid: the refusal during a real background wake.
