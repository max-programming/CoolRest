# Contributing to CoolRest

Thanks for your interest in contributing! CoolRest aims to stay fast, native, calm, and zero-privilege.

## Design principles

- **Zero privileges, zero network calls:** Keep all telemetry read-only (`IOKit`, `libproc`, `sysctl`) and offline.
- **Near-zero idle overhead:** Never spawn shell subprocesses on every sensor tick, and avoid triggering unnecessary menu bar redraws.
- **Calm, high-contrast UI:** Match the 3-size Geist type scale, respect Light & Dark mode (including macOS Liquid Glass), and honor `accessibilityReduceMotion`.

## Local development

```sh
# Run the Swift Testing suite
swift test

# Build a signed local .app bundle
./build-app.sh

# Build and install to /Applications/CoolRest.app
./build-app.sh --install
```

## Visual verification

For UI changes, render deterministic Light and Dark snapshots before opening a PR:

```sh
.build/CoolRest.app/Contents/MacOS/CoolRest --snapshot /tmp/coolrest-snaps --appearance dark --scenario hot
.build/CoolRest.app/Contents/MacOS/CoolRest --snapshot /tmp/coolrest-snaps --appearance light --scenario hot
```

Attach before/after screenshots to your pull request when changing layout, charts, or motion.
