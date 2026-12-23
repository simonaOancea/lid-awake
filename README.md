# lid-awake

A menu bar app that stops your MacBook sleeping when you close the lid, for as
long as Claude Code is still working. When the work is done, the battery is
low or the Mac gets warm, it lets the Mac sleep, and tells you what happened.

It is built for one person's MacBook (Apple silicon, macOS 27) and is not a
packaged product. Read "Things to know" before installing it on yours.

## What it does

- **Holds.** While at least one Claude Code session is running a turn, the Mac
  stays awake with the lid shut. A session waiting at the prompt does not count.
- **Only if Claude was working when you shut the lid.** A Mac that went to
  sleep stays asleep until you open it, even if a session gets new work during
  one of macOS's background wakes.
- **Lets go.** One minute after the last session stops, the Mac sleeps.
- **Stops for safety**, whatever the sessions are doing (one exception: at an
  external display, see "Things to know"):

  | Rule | Stops when |
  |---|---|
  | Battery | on battery at 20% or less |
  | Heat | macOS reports heat level 2 or more; or level 1 or more for 3 minutes on battery |
  | Time | the lid has been shut for 2 hours |
  | App silent | the app has not asked for 30 seconds |

- **Tells you.** A summary under the menu bar icon when you open the lid. With
  the lid shut: a soft tick every ten seconds while it holds, a falling tone
  when Claude finishes or waits for your answer, three beeps on a safety stop.
  And, if you set it up, an iMessage to your own phone for each stop, except
  when the app itself is what failed.

## How it is built

Two parts. A small guard runs as root, owns the `disablesleep` power setting
and enforces the safety stops. The menu bar app runs as you, watches Claude
Code's session records and asks the guard to hold. If the app crashes or
hangs, the guard stops holding within about 35 seconds.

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
- **At an external display the lid-shut rules are off.** Lid closed with a
  monitor in use means the Mac is a desktop, so the time and heat limits do not
  apply; only the battery rule does. macOS also lists virtual displays (Sidecar,
  AirPlay, some remote-desktop tools) as external. If one is still connected
  when the Mac goes into a bag, lid-awake holds without those limits and plays
  and sends nothing. The menu then says "Awake at a display: time and heat
  limits are off", and the app's log records what macOS listed.
- **It reads Claude Code's own bookkeeping** (`~/.claude/sessions/*.json`),
  which is not a public interface and can change in any release. If the format
  changes, lid-awake stops holding; it does not hold for ever.
- **The app is signed for your Mac only.** After every rebuild macOS asks again
  whether lid-awake may control Messages. Use "Send a test message" once after
  each install, at your desk: nobody can click "Allow" with the lid shut.
- **Heat.** Measured once: eight minutes of full load on every core with the
  lid shut, on battery, on a desk. macOS's heat level stayed at 0, so the heat
  rules have never fired on real heat. A bag is warmer than a desk. Do not
  count on the heat rules alone there: the stop that has been seen working on
  a real lid is the two-hour time limit.
- **Wait for the filled cup before you shut the lid.** It can take up to ten
  seconds from Claude starting to work until the Mac is held. Shut the lid
  sooner and the Mac sleeps, and it stays asleep until you open it.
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
