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
