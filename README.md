# TapLaunch

**Turn iPhone Shortcuts into an on-demand remote launcher for your Mac.** Tap an iPhone shortcut and bring back an AI assistant or open any pre-approved Mac app through your own iCloud Drive — with no iPhone app, no server, and no always-on background process on the Mac.

**English** · [简体中文](README.zh-CN.md) · [Architecture](docs/ARCHITECTURE.md) · [Development](docs/DEVELOPMENT.md) · [Landscape](docs/LANDSCAPE.md) · [Wake options](docs/WAKE_OPTIONS.md)

[![Platform](https://img.shields.io/badge/platform-macOS%2014%2B-black)](#install-and-use)
[![Language](https://img.shields.io/badge/Swift-SwiftUI-orange)](app)
[![Dependencies](https://img.shields.io/badge/dependencies-none-success)](docs/ARCHITECTURE.md)
[![Resident process](https://img.shields.io/badge/resident%20process-zero-blue)](docs/ARCHITECTURE.md)

---

## Why TapLaunch?

Your Mac may be sitting at home running AI assistants, coding agents, and the everyday apps you depend on. When you are away from the desk, it is easy to run into situations like these:

- A desktop AI assistant or agent client exits accidentally, and you want to bring it back on the Mac without opening a remote desktop session;
- Memory pressure or a crowded process list stops a pile of tasks, and you need to relaunch the key apps to get moving again;
- You just want to open an app, restart a stuck one, or launch your whole working set with one tap from your iPhone;
- You do not want to keep a remote-control client resident on the Mac, open SSH or forwarded ports, run a VPN, or route commands through a third-party server.

TapLaunch takes a deliberately small route: **an iPhone Shortcut writes a file into iCloud Drive → macOS's built-in `launchd` notices the folder change → the on-demand `TapLaunch Helper` starts → it performs a locally approved action → it exits immediately.** The iPhone only needs the built-in Shortcuts app, and the Mac keeps no always-running TapLaunch process in memory.

> **Read this boundary first:** TapLaunch works only on a Mac that is **awake, logged in, online, and syncing iCloud Drive**. It cannot wake a sleeping Mac or power on a Mac that is turned off. It is not a remote desktop or an arbitrary command runner. See [Wake options and limits](docs/WAKE_OPTIONS.md).

## Typical use cases

| Scenario | How it works |
| --- | --- |
| Remotely bring back or restart an AI assistant | Create a **Restart** or **Open** button for an AI assistant or agent client that runs as a macOS app (for example, Muse or T3 Code). If it crashes, quits, or gets stopped, tap the shortcut on your iPhone to launch it again. |
| Wake up any Mac app | Generate a separate shortcut button for Chrome, Notes, Terminal, or any installed app. Put it on the Home Screen, Lock Screen, or the Action Button. |
| One-tap work setup | Group several apps into one button, such as "Work mode" = editor + browser + chat app. |
| Remotely quit or restart a memory-hungry app | **Quit** sends a normal termination request so the app can save or show a save dialog. **Restart** requests a graceful quit, waits up to 20 seconds, then reopens the app. It never force-kills. |
| Pause a button temporarily | Pause a single button without re-importing its shortcut; resume it later. |
| Clean up old shortcuts | After deleting a Mac button, TapLaunch can locate the matching Shortcuts entry and bring up the system delete confirmation for you. You still press the final Delete button. |

## Features

- **Zero resident process**: every button shares **one** on-demand `launchd` job named `TapLaunch Helper`. macOS starts it only when the iCloud `TapLaunch` folder changes, and it exits as soon as it finishes. The configuration app also quits when its last window closes.
- **No iPhone app required**: buttons are system Shortcuts, so they work on the Home Screen, Lock Screen, Action Button, and with Siri.
- **English-first bilingual UI**: the app defaults to English and can switch to Simplified Chinese from the language picker at the bottom of the sidebar.
- **No server or account**: no vendor cloud, no VPN, no open ports, no telemetry, and no third-party dependencies. Trigger signals travel only through your own iCloud Drive.
- **Native SwiftUI macOS app**: macOS 14+, about 1.8 MB for the app bundle, with a button library, action editor, app picker, logs, and leftover-shortcut cleanup.
- **Automatic shortcut generation and signing**: pick apps and TapLaunch generates `.shortcut` files signed through Apple's `shortcuts sign --mode anyone`. Open the file and tap **Add Shortcut** to import it.
- **Local whitelist security model**: the helper never reads trigger file contents as instructions. Only actions and Bundle IDs in the local `config.json` can be executed.
- **Recoverable local installs**: install, repair, pause, resume, and uninstall are idempotent. Generated plists pass `plutil -lint`, registrations are verified with `launchctl print`, and failures roll back.
- **Low notification noise**: all buttons share one background helper. Everyday edits only update local config files and do not rewrite the service, so macOS does not repeat background-activity notifications.

## How it works

```mermaid
flowchart LR
    A["iPhone Shortcut<br/>generate random number"] --> B["Save to iCloud Drive<br/>Shortcuts/TapLaunch/&lt;id&gt;.txt"]
    B --> C["macOS launchd<br/>WatchPaths on the TapLaunch folder"]
    C --> D["Start TapLaunch Helper on demand"]
    D --> E{"Check each button's<br/>file metadata / stamp / lock / debounce"}
    E -- "nothing valid" --> X["Exit immediately"]
    E -- "valid trigger" --> F["Open / quit / restart<br/>whitelisted apps"]
    F --> X
```

1. On iPhone, the shortcut generates a random number and overwrites `iCloud Drive/Shortcuts/TapLaunch/<button-id>.txt`.
2. Once iCloud syncs the change to the Mac, macOS's built-in `launchd` notices the `TapLaunch` folder change through `WatchPaths` and starts `TapLaunch Helper`.
3. The helper inspects only file metadata (inode, modification time) and compares it with each button's `.stamp`. File locking, a time window, and per-button debounce filter out registration wakes, duplicate iCloud writes, and stale events.
4. A validated button runs its action: `open -b <Bundle ID>` starts or foregrounds an app, and `NSRunningApplication.terminate()` requests a graceful quit. Restart waits for the app to exit before reopening it.
5. Logs go into that button's directory and the helper exits. **No resident process is left taking up memory.**

Read [Architecture](docs/ARCHITECTURE.md) for the full design, state checks, and security model.

## Install and use

### Option 1: Download a release

Download `TapLaunch.dmg` from [Releases](https://github.com/Karson421/taplaunch/releases), open it, and drag `TapLaunch.app` into Applications.

About the current prebuilt app:

- Built for **Apple Silicon** Macs running macOS 14 or later;
- Ad-hoc signed and **not notarized by Apple**. On first launch, allow it in **System Settings → Privacy & Security → Open Anyway** (or right-click the app and choose Open).

### Option 2: Build from source

You need macOS 14+ and the Swift toolchain (installing Xcode Command Line Tools is enough; there is no Xcode project file):

```bash
git clone https://github.com/Karson421/taplaunch.git
cd taplaunch

scripts/app.sh    # build the SwiftUI app, TapLaunch Helper, generator, and icon; outputs dist/TapLaunch.app
scripts/dmg.sh    # verify the signature and create dist/TapLaunch.dmg
open dist/TapLaunch.app
```

The scripts use only Apple tools (`swiftc`, `codesign`, `iconutil`, `hdiutil`) and have no third-party dependencies. `scripts/build.sh` compiles only the command-line helper into `.build/`.

### First-time setup

1. Open TapLaunch and click **Choose apps**. Pick one or more apps.
   - By default, each app becomes its own **Open** shortcut button.
   - Choose **Combine into one** to group several apps under one button and one shortcut.
   - Open buttons with the same app set are skipped automatically.
2. Confirm the name and click **Confirm and configure**. TapLaunch installs the listener, generates and signs the shortcuts, and opens the first exported file. Click **Add Shortcut** in the system window, then open and import the remaining files one by one.
3. Use **Reveal trigger files in Finder** in the bottom-left corner, then right-click the iCloud `TapLaunch` folder and choose **Keep Downloaded** so macOS does not evict the trigger files.
4. With Shortcuts syncing enabled on the same Apple ID, add the buttons to your iPhone Home Screen, Lock Screen, or Action Button. Tap one and check the **Logs** panel in TapLaunch on the Mac.

> Adding a shortcut always requires you to click **Add Shortcut** in the system window; Apple does not allow apps to install shortcuts silently. Signing sends a copy of the shortcut to Apple for validation.

### Actions

| Action | Behavior |
| --- | --- |
| **Open** | Starts the target app if it is not running; foregrounds it if it is already running. |
| **Quit** | Sends a graceful quit request only to running target apps. Apps can still save or show a save dialog; processes are never force-killed. |
| **Restart** | Requests running target apps to quit gracefully, waits up to 20 seconds, then reopens them. If the timeout expires, it records an error instead of force-killing. |

A button can target multiple apps. Each button triggers and debounces independently. The old Toggle mode has been removed.

## Permissions, privacy, and security

- **Signal source**: only devices signed in to the same Apple ID and syncing iCloud Drive can write trigger files.
- **Whitelist execution**: `TapLaunch Helper` loads only local config files under `~/Library/Application Support/TapLaunch/<button-id>/config.json`. Action IDs and Bundle IDs are validated against strict formats. Trigger file contents never become commands or arguments.
- **No server, no telemetry**: no third-party dependencies, no analytics, no open network ports, no account system.
- **No force-kill**: quit and restart use normal termination requests. An app with unsaved changes may sit on a save dialog; logs record `quit-requested` or a timeout error rather than calling `kill -9`.
- **Accessibility is only for shortcut cleanup**: only the auto-locate flow in **Delete and open Shortcuts** needs Accessibility permission. It selects the matching shortcut and opens the system delete confirmation, then **stops**; you press the final Delete button. Without the permission, you can still copy the name and search manually.
- **Ad-hoc signing and permission resets**: the current development build uses ad-hoc signing, and macOS binds Accessibility grants to the code signature. After rebuilding, remove the old TapLaunch entry in **System Settings → Privacy & Security → Accessibility**, then add the current app again. This does not affect open/quit/restart.
- **System background notice**: macOS may show one **App Background Activity — TapLaunch Helper…** notice the first time the helper is registered (or when a new version updates the helper). This is macOS Background Task Management, not a TapLaunch warning. Normal button edits do not rewrite the service and do not repeat it.

### Local files

| Location | Purpose |
| --- | --- |
| `~/Library/Application Support/TapLaunch/TapLaunch Helper` | Shared on-demand helper started by `launchd`. |
| `~/Library/Application Support/TapLaunch/<button-id>/` | Per-button `button.json`, `config.json`, `.stamp`, debounce record, exported shortcut, `events.log`, and `errors.log`. |
| `~/Library/LaunchAgents/local.taplaunch.helper.plist` | The single user LaunchAgent watching the iCloud `TapLaunch` folder. |
| `~/Library/Application Support/TapLaunch/events.log` / `errors.log` | Helper stdout/stderr captured by `launchd`. |
| iCloud Drive `Shortcuts/TapLaunch/<button-id>.txt` | Per-button trigger file; kept by default after a button is deleted. |

## Known limitations

- **The Mac must already be awake, logged in, online, and syncing iCloud Drive.** A sleeping or powered-off Mac cannot receive iCloud file events. For power and wake options, see [Wake options and limits](docs/WAKE_OPTIONS.md).
- **Depends on iCloud sync**: delivery can be delayed by seconds or lost to network, iCloud queue, or "Optimize Storage" eviction. There is no success receipt on the iPhone.
- **Quit/restart is not a force quit**: unsaved documents can block the app on a save dialog. Quitting an AI assistant may end its current session or agent; save your work first. Restart waits at most 20 seconds.
- **Not a remote desktop, SSH, or general automation tool**: only whitelisted App actions are supported; arbitrary commands or scripts from the phone are rejected.
- **Prebuilt DMG is not notarized**: it is Apple Silicon and ad-hoc signed. On strict Gatekeeper setups, build from source or use a Developer ID signed and notarized build.
- **Accessibility must be re-granted after rebuilding**: see the note above.

## Project structure

```text
.
├── app/                       # SwiftUI macOS app source
│   ├── TapLaunch.swift        # Main window, sidebar, button editor, install flow
│   ├── Setup.swift            # App picker and initial configuration wizard
│   ├── Cleanup.swift          # Leftover shortcut cleanup and auto-locate
│   ├── ShortcutMenu.swift     # Accessibility-based shortcut locate + system delete confirmation
│   ├── ShortcutLibrary.swift  # shortcuts list / exported-name matching
│   ├── Engine.swift           # Local install, LaunchAgent, shortcut signing
│   └── Theme.swift            # Design tokens and shared UI components
├── handler/phase0.swift       # TapLaunch Helper source (CLI + WatchPaths validation + execution)
├── scripts/                   # Build, DMG, icon, and shortcut generation scripts
├── shortcuts/template.plist   # Native Shortcuts action template
├── tests/                     # Smoke, cleanup, naming, protocol, and local verification scripts
├── docs/                      # English architecture, development, landscape, and wake docs
├── docs/zh-CN/                # Simplified Chinese documentation
├── README.zh-CN.md            # Simplified Chinese introduction page
└── config.example.json        # Example config for the command-line helper
```

## Documentation and development

- [Architecture](docs/ARCHITECTURE.md) — components, trigger validation, shared helper, shortcut generation/cleanup, security model, and macOS permissions.
- [Development](docs/DEVELOPMENT.md) — build workflow, coding constraints, tests, release checklist, and isolated test setup.
- [Landscape](docs/LANDSCAPE.md) — how TapLaunch compares with remote-control products and DIY approaches.
- [Wake options and limits](docs/WAKE_OPTIONS.md) — lock, sleep, and power-off states, plus ways to keep a Mac reachable.

Quick verification from the repository root:

```bash
# Build the app
scripts/app.sh

# Engine smoke tests (temporary home + unique launchd label; real buttons are untouched)
swiftc -module-cache-path .build/modules -enable-bare-slash-regex \
  app/Localization.swift app/Engine.swift tests/AppSmoke.swift -o .build/smoke
.build/smoke

# Cleanup matching tests
swiftc -module-cache-path .build/modules -enable-bare-slash-regex \
  app/Localization.swift app/Engine.swift app/ShortcutLibrary.swift tests/Cleanup.swift -o .build/test-cleanup
.build/test-cleanup

# Config validation, concurrency deduplication, and plist checks
tests/check.sh
```

## License

This repository is public for viewing and portfolio purposes and does **not** include an open-source license; all rights are reserved by the author unless stated otherwise. No MIT license is applied to TapLaunch.

---

**English** · [简体中文](README.zh-CN.md) · [Architecture](docs/ARCHITECTURE.md) · [Development](docs/DEVELOPMENT.md) · [Landscape](docs/LANDSCAPE.md) · [Wake options](docs/WAKE_OPTIONS.md)
