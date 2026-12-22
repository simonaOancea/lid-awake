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
