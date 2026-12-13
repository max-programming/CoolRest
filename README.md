<div align="center">

<img src="docs/logo.png" alt="CoolRest app icon" width="128" height="128">

# CoolRest

**Know why your MacBook palm rest is hot — right from your menu bar.**

A lightweight, native SwiftUI menu bar app that monitors battery temperature, live power flow, Docker stacks, swap pressure, and active load — with zero root helpers and zero telemetry.

[![CI](https://github.com/max-programming/CoolRest/actions/workflows/ci.yml/badge.svg)](https://github.com/max-programming/CoolRest/actions/workflows/ci.yml)
![Platform](https://img.shields.io/badge/macOS-14%2B%20(Apple%20Silicon)-black)
![Swift](https://img.shields.io/badge/Swift-6-F05138)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/menubar-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/screenshots/menubar-light.png">
  <img alt="CoolRest escalating menu bar states from 30°C cool to 42°C hot" src="docs/screenshots/menubar-dark.png" width="325">
</picture>

<br/><br/>

<table>
  <tr>
    <td align="center">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/overview-dark.png">
        <source media="(prefers-color-scheme: light)" srcset="docs/screenshots/overview-light.png">
        <img alt="CoolRest popover overview showing live power flow and heat diagnosis" src="docs/screenshots/overview-dark.png" width="360">
      </picture>
    </td>
    <td align="center">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/detail-dark.png">
        <source media="(prefers-color-scheme: light)" srcset="docs/screenshots/detail-light.png">
        <img alt="CoolRest thermal and stacked power history charts" src="docs/screenshots/detail-dark.png" width="360">
      </picture>
    </td>
  </tr>
</table>

</div>

---

## Why CoolRest?

On a MacBook Pro, the **battery cells sit directly underneath the aluminum palm rest**. When you plug a high-wattage adapter (like a 140W USB-C brick) into a low battery, macOS fast-charges at **80–90 W**, pushing battery temperature past **42°C (108°F)** — making the palm rest uncomfortable to type on even when your CPU is 95% idle and the fans barely spin.

CoolRest watches that exact battery sensor alongside your system draw, Docker containers, SSD swap, and top processes, and tells you in plain English **why** it's heating up and **what to do** in one click.

## Features

- **Escalating dot-matrix menu bar icon** — Stays quiet monochrome when cool, shifts to amber when fast-charging or warm, and red when hot. Only redraws when the displayed degree or state changes.
- **Live power-flow diagram** — See at a glance how watts move between your USB-C adapter, your Mac's system load, and the battery (charging, bypass, charger + battery assist, or on battery).
- **Plain-English heat diagnosis** — Automatically identifies whether heat is coming from fast charging, running Docker stacks, high CPU/GPU load, or heavy SSD swap, with a one-click suggested action.
- **10-minute thermal & power charts** — Track palm-rest temperature against your custom Warm/Hot threshold lines alongside a stacked System + Charge wattage chart.
- **Docker stack cleanup** — Automatically detects Docker Desktop, OrbStack, and Colima sockets, groups running containers by project/compose stack, and lets you stop individual stacks or all containers in one click.
- **Active load & safe quit** — Inspect top CPU/RAM processes with native app icons and hover to quit user apps (system processes are always protected).
- **Smart macOS notifications** — Sustained-threshold alerts (no spam on brief spikes), configurable cooldown, 30-minute snooze, and optional cool-down confirmation.
- **Native macOS polish** — Pure Swift 6 + SwiftUI, Light & Dark mode, tuned for macOS Liquid Glass, global shortcut, right-click menu bar controls, and Launch at Login.

## Privacy & Architecture

CoolRest is intentionally **read-only and zero-privilege**:

- **100% offline** — Zero network calls, zero analytics, no account.
- **No root helper & no SMC writes** — Never asks for your admin password, never installs a privileged daemon, and never requires Accessibility or Screen Recording permissions.
- **Direct system APIs** — Reads battery & power telemetry via `IOKit` (`AppleSmartBattery` / `AppleSmartBatteryPack` / `IOAccelerator`), memory & swap via `sysctl` / `host_statistics64`, and processes via `libproc` (`proc_pid_rusage`). Zero shell polling for telemetry.
- **Tiny footprint** — ~1.2 MB native Apple Silicon binary running at ~0% CPU.

> **Looking for hardware 80% charge limiting?** CoolRest pairs cleanly with macOS's built-in **Charge Limit** (*System Settings → Battery* on macOS 26.4+) or open-source SMC limiters like [actuallymentor/battery](https://github.com/actuallymentor/battery), without conflicting with system power daemons.

## Installation

### Homebrew (Recommended)

Requires **macOS 14+** on **Apple Silicon**.

```sh
brew install --cask max-programming/tap/coolrest
xattr -cr /Applications/CoolRest.app
```

To upgrade later:

```sh
brew upgrade --cask max-programming/tap/coolrest
xattr -cr /Applications/CoolRest.app
```

> CoolRest is ad-hoc signed rather than Apple Developer notarized, so `xattr -cr` clears macOS Gatekeeper's quarantine flag once after installing. (On Homebrew 5+, approve the tap with `brew trust max-programming/tap` if prompted.)

### Download from Releases

1. Download the latest `CoolRest-*-arm64.dmg` (or `.zip`) from [GitHub Releases](https://github.com/max-programming/CoolRest/releases).
2. Drag **CoolRest.app** into `/Applications`.
3. If macOS Gatekeeper warns on an ad-hoc signed build, remove the quarantine attribute once:
   ```sh
   xattr -cr /Applications/CoolRest.app
   open /Applications/CoolRest.app
   ```

### Build from Source

Requires **macOS 14+** on **Apple Silicon** and **Swift 6** (Xcode 16+ or Xcode Command Line Tools).

```sh
git clone https://github.com/max-programming/CoolRest.git
cd CoolRest
./build-app.sh --install
open /Applications/CoolRest.app
```

To run the unit test suite:

```sh
swift test
```

To render Light & Dark preview PNGs of every screen without touching your menu bar:

```sh
.build/CoolRest.app/Contents/MacOS/CoolRest --snapshot /tmp/coolrest-snaps --appearance dark --scenario hot
.build/CoolRest.app/Contents/MacOS/CoolRest --snapshot /tmp/coolrest-snaps --appearance light --scenario hot
```

## Acknowledgments

- Visual design language, density, dot-matrix identity, and Liquid Glass polish are heavily inspired by [WhatThePort](https://github.com/tomjohndesign/what-the-port) (MIT) by Tomjohn.
- Typography uses [Geist & Geist Mono](https://vercel.com/font) by Vercel under the SIL Open Font License 1.1 (`Resources/Fonts/OFL.txt`).

## License

[MIT](LICENSE) © 2026 [Usman S.](https://usmans.me)
