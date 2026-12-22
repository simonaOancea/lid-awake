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
