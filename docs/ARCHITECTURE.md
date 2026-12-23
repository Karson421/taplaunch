# Architecture and Implementation

This document explains how TapLaunch works, why it is built this way, its security boundaries, and the macOS integration details. For installation and usage, start with the [README](../README.md). 中文版：[架构与实现原理](zh-CN/ARCHITECTURE.md).

## 1. Design Goals

TapLaunch exists to solve one focused problem: **trigger pre-approved Mac app actions from an iPhone in a lightweight, reliable way, without leaving a resident background process on the Mac.**

### Goals

1. **Zero resident process**: the configuration app exits when its last window closes. There is no menu bar daemon, no always-running helper, and no polling loop. macOS's built-in `launchd` starts the helper on demand.
2. **No iPhone app**: buttons are system Shortcuts that can live on the Home Screen, Lock Screen, or Action Button.
3. **No server**: no account system, vendor cloud, VPN, forwarded port, or third-party relay. Trigger signals travel only through the user's own iCloud Drive.
4. **Local whitelist security model**: a phone can trigger only actions configured on the Mac. Trigger file contents never become commands, scripts, or paths.
5. **Recoverable, idempotent, no data loss**: install, repair, pause, resume, and uninstall can be repeated safely. Quit and restart use graceful termination and never force-kill.
6. **Small footprint**: native Swift and SwiftUI with no third-party dependencies. The app bundle is about 1.8 MB and the DMG is about 1.6 MB.

### Non-goals

- Not a general remote command runner, SSH client, remote desktop, or file transfer tool.
- Cannot power on a Mac that is off, or wake a sleeping Mac. See [Wake Options and Limits](WAKE_OPTIONS.md).
- Does not accept arbitrary phone input or scripts; only whitelisted local app actions.
- No phone-side "action completed" receipt in v1; logs stay on the Mac.
- Toggle mode has been removed. Actions are explicitly **Open**, **Quit**, or **Restart** to avoid ambiguous state and accidental operations.

## 2. Components

```text
┌──────────────────────── iPhone ────────────────────────┐
│ Shortcut: Random Number (1…9999999999)                 │
│           → Save File, overwrite                        │
│             Shortcuts/TapLaunch/<button-id>.txt         │
└──────────────────────────┬─────────────────────────────┘
                           │ iCloud Drive sync
                           ▼
┌──────────────────────── macOS ─────────────────────────┐
│ launchd (built into macOS)                              │
│   WatchPaths = .../iCloud~is~workflow~my~workflows/     │
│                 Documents/TapLaunch                     │
│   Label = local.taplaunch.helper                        │
└──────────────────────────┬─────────────────────────────┘
                           │ start on folder change
                           ▼
┌──────────────────── TapLaunch Helper ──────────────────┐
│ Read ~/Library/Application Support/TapLaunch/<id>/      │
│   config.json (whitelist) and button.json               │
│ Check trigger metadata, stamp, file lock, and debounce  │
│ Run open -b / terminate() / restart                     │
│ Write button events.log / errors.log, then exit         │
└─────────────────────────────────────────────────────────┘
```

Local components:

| Component | Location | Lifecycle |
| --- | --- | --- |
| SwiftUI configuration app | `dist/TapLaunch.app` (or `/Applications`) | Opened by the user; quits when its last window closes |
| Shared helper | `~/Library/Application Support/TapLaunch/TapLaunch Helper` | Started on demand by `launchd`; exits after one run |
| LaunchAgent | `~/Library/LaunchAgents/local.taplaunch.helper.plist` | Persistent configuration managed by macOS `launchd`; no resident process |
| Per-button config | `~/Library/Application Support/TapLaunch/<button-id>/` | Persisted; removed when that button is deleted |
| Trigger folder | iCloud Drive `Shortcuts/TapLaunch/` | Synced by iCloud; one `.txt` per button |

## 3. Button Model

Each button is a `ButtonSpec` stored at `~/Library/Application Support/TapLaunch/<id>/button.json`:

```json
{
  "id": "7f5674d8-7330-41b7-9b3c-ffac0d405246",
  "name": "Muse",
  "mode": "open",
  "bundleIDs": ["com.meta.endo"],
  "enabled": true,
  "debounceSeconds": 10
}
```

- `id`: lowercase UUID (or the legacy test ID), also used as the directory and trigger file name.
- `name`: local display name, at most 60 characters, without `/` or `:`.
- `mode`: `open` / `close` / `restart`.
- `bundleIDs`: whitelist of target app Bundle IDs. Apps are addressed by Bundle ID, not display name.
- `enabled`: `false` while paused. The shared helper stays registered, but `load()` filters this action out of `config.json`, so it never runs.
- `debounceSeconds`: per-button deduplication window, default 10 seconds, allowed 1…3600.

The `config.json` in the same directory is the whitelist the helper actually reads:

```json
{
  "version": 1,
  "actions": [
    {
      "id": "7f5674d8-7330-41b7-9b3c-ffac0d405246",
      "name": "Muse",
      "mode": "open",
      "enabled": true,
      "bundleIDs": ["com.meta.endo"],
      "debounceSeconds": 10
    }
  ]
}
```

`load()` validates: version 1, at least one action; action ID matches `[a-z0-9][a-z0-9-]{0,62}` and is unique; Bundle IDs are reverse-DNS values with no duplicates; `debounceSeconds` is 1…3600; and only `enabled == true` actions are returned. Any validation failure refuses execution.

## 4. Trigger Flow and False-Trigger Filtering

### 4.1 launchd WatchPaths

Each enabled button has a trigger file:

```text
~/Library/Mobile Documents/iCloud~is~workflow~my~workflows/Documents/TapLaunch/<button-id>.txt
```

All buttons share one LaunchAgent whose `WatchPaths` points at the whole `TapLaunch` folder:

```xml
<key>Label</key><string>local.taplaunch.helper</string>
<key>WatchPaths</key><array>
  <string>.../Documents/TapLaunch</string>
</array>
<key>ThrottleInterval</key><integer>1</integer>
<key>ProgramArguments</key><array>
  <string>.../TapLaunch Helper</string>
  <string>watch-all</string>
  <string>.../Application Support/TapLaunch</string>
  <string>.../Documents/TapLaunch</string>
</array>
```

`WatchPaths` can start the helper when the job is registered, when iCloud replaces a file, or when another button's file changes. launchd does not say which file changed and does not guarantee exactly-once delivery. The helper therefore keeps per-button state to decide whether to act.

### 4.2 Metadata Only

The helper **never reads trigger file contents as instructions**. It uses `lstat` to read:

```text
<inode>:<mtime seconds>:<mtime nanoseconds>
```

It compares that value with the button's `<id>.stamp` file:

1. Current metadata equals `.stamp` → skip (for example, a registration wake).
2. Modification time did not advance (`modified <= old`) → skip (file replacement or clock rollback).
3. Modification time is older than 300 seconds relative to now, or more than 60 seconds in the future → update `.stamp` and skip (stale event or future timestamp).
4. Validation passes → write the new `.stamp`, then continue to debounce.

The random number only ensures iCloud and the filesystem see a real write event. Even if the file contains arbitrary text, it cannot change which action runs.

### 4.3 Locks and Debounce

Each button directory contains:

- `live-<id>.last`: the last execution timestamp. It is opened with `O_CREAT | O_RDWR | O_NOFOLLOW` and locked with `flock(LOCK_EX)` so concurrent helper runs cannot execute the same button at once.
- If now minus `.last` is less than `debounceSeconds`, skip; otherwise write the current time and execute.

Even if iCloud writes repeatedly or a single change triggers several launchd wakes, each button runs at most once inside its debounce window. Different buttons have separate `.stamp` and `.last` files and do not interfere.

### 4.4 Logs

- Events go to the button's `events.log` (trigger time, action ID, results such as `opened com.meta.endo` or `quit-requested com.google.Chrome`).
- Metadata errors, permission issues, open failures, and quit timeouts go to `errors.log`.
- Helper stdout/stderr captured by `launchd` goes to `events.log` / `errors.log` in the application-support root.
- The app's **Logs** panel shows the current button's `events.log` and `errors.log`.

Log timestamps are in UTC. There is no phone-side receipt, so an entry in these logs is the reliable evidence that the Mac processed the action.

## 5. Execution Semantics

`Action.plan(running:)` chooses targets from the mode and current running state:

| Mode | App state | Behavior |
| --- | --- | --- |
| `open` | Not running | `/usr/bin/open -b <bundleID>` launches it |
| `open` | Running | `open -b` brings it to the front |
| `close` | Running | `NSRunningApplication.terminate()` sends a normal quit request |
| `close` | Not running | Nothing to do |
| `restart` | Any | Requests running targets to quit, waits up to 20 seconds for exit, then opens them with `open -b` |

Constraints:

- Never uses `kill -9` or force termination. A refused quit, save dialog block, or 20-second timeout records an error rather than killing the app.
- Quitting or restarting an AI assistant may interrupt its session, agent, or unsaved content; the app's warning text calls out known cases.
- Multiple target apps in a button are processed in configuration order. `open` / `restart` open each app with `open -b`; `close` only targets running apps in the plan.
- A non-zero `open` exit code is recorded as a failure in `errors.log`.

## 6. Why One Shared Helper

Early prototypes created one LaunchAgent per button (`local.taplaunch.button.<id>.plist`) and copied a `probe` executable per button. The isolated model was simple, but in real use it caused a clear problem: **every new button, edit, pause, or resume wrote a new plist or helper, and macOS Background Task Management (BTM) treated it as a new background item, repeatedly showing “App Background Activity — probe can run in the background.”**

The current design uses:

1. One shared `local.taplaunch.helper.plist` and one `TapLaunch Helper` for all buttons.
2. `WatchPaths` watches only the `TapLaunch` folder. When woken, the helper scans local button directories and determines which trigger changed.
3. Adding, editing, pausing, or resuming a button updates only local `config.json` / `button.json`; it does not rewrite the plist or helper binary.
4. `ensureHelperBinary()` replaces the helper only when bytes differ. `ensureSharedHelper()` rewrites/registers the plist only when bytes differ or the job is not loaded.
5. Legacy per-button plists and `probe` executables are cleaned up on the first refresh after upgrading.

The trade-off: buttons share launchd's `ThrottleInterval` (set to 1 second), while each button keeps its own 10-second debounce and deduplication. Normal taps feel immediate, and macOS sees one stable background item. The first registration of `local.taplaunch.helper` or an update to the helper binary may still produce one system background-activity notice; that is BTM behavior, not a custom TapLaunch notification.

## 7. Shortcut Generation

`shortcuts/template.plist` stores two native Shortcuts actions derived from a working shortcut:

1. `is.workflow.actions.number.random`: generate a random number in 1…9999999999.
2. `is.workflow.actions.documentpicker.save`: `Ask Where to Save = false`, `Save File Overwrite = true`, destination rewritten to `TapLaunch/<button-id>.txt`, input bound to the random-number output.

Generation (`scripts/shortcut.swift` / the app's bundled `generate`):

- Validate the template structure and original destination path;
- Replace `WFFileDestinationPath` with `TapLaunch/<id>.txt` and set `WFWorkflowName`;
- Write an unsigned binary plist `.shortcut`;
- The app then calls `/usr/bin/shortcuts sign --mode anyone --input … --output …` and writes the signed copy to the button's `Export/` folder.

Shortcut name rules (`ButtonSpec.shortcutName`):

- Prefix `TapLaunch · <action> `, for example `TapLaunch · Open Google Chrome + T3 Code (Beta)`;
- A custom local name is appended when it is not redundant and fits;
- `/` and `:` become full-width characters; control characters become spaces;
- Total length stays within 210 UTF-8 bytes; very long app lists are abbreviated with an app count.
- Action names follow the app's active language: **Open / Quit / Restart** in English, **打开 / 退出 / 重启** in Simplified Chinese. The `TapLaunch · ` prefix stays the same so library matching works in both languages.

## 8. Auto-Locate and Shortcut Cleanup

"Delete and Open Shortcuts" handles the case where deleting a local button leaves its shortcut behind in the Shortcuts app.

1. `ShortcutLibrary` reads the library through `shortcuts list --show-identifiers` and matches candidates by exported file names and the `TapLaunch · ` prefix.
2. When the user requests a locate, `ShortcutMenu.request` requires Accessibility permission (`AXIsProcessTrusted()`) and re-checks that the target name is unique in the library.
3. It opens the Shortcuts app, finds the library window through Accessibility APIs, focuses the search field, types the target name, and confirms there is exactly one matching button card.
4. It verifies the card position with `AXUIElementCopyElementAtPosition`, posts a right-click event to open the context menu, waits for `deleteMenuItemActivated:`, and triggers it.
5. It checks that the system delete confirmation sheet mentions the target name (identifying the `action-button-2` Cancel button and related elements), then **stops** and leaves the final Delete click to the user.

Constraints:

- TapLaunch never presses the final Delete button and never deletes silently.
- Duplicate names, focus changes, unconfirmed cards, or unverifiable menus abort with an explanation rather than guessing.
- Nothing outside the Shortcuts library is modified.
- This feature needs Accessibility permission. Because the app uses ad-hoc signing, every rebuild looks like a new app to macOS, so the permission must be granted again.

## 9. Security and Privacy Model

### Threat Boundaries

- **Who can change iCloud trigger files**: devices signed in to the same Apple ID with access to that iCloud Drive. The worst they can trigger is a whitelisted local Open/Quit/Restart action; they cannot inject commands or read file contents.
- **Trigger file contents**: never parsed as instructions; the helper compares metadata only. The trigger filename comes from a local whitelisted action ID (`<id>.txt`), never from iCloud content.
- **Local configuration**: `config.json` lives in the user's home directory under user control. The helper runs as the logged-in user without root.
- **Shortcut signing**: `shortcuts sign --mode anyone` sends a shortcut copy to Apple for validation, as required by Apple's signing flow. TapLaunch sends no other data.
- **No third-party dependencies**: no networking libraries, databases, or analytics SDKs; the app bundle contains only our compiled Swift code and resources.

### Data Flow Privacy

TapLaunch creates no account, sends no telemetry, runs no server, and opens no listening ports. The only data path between iPhone and Mac is one text file per button in iCloud Drive; the random number carries no business data and only produces a detectable write event.

## 10. macOS Permissions and Signing Details

### Accessibility

Used only to drive the Shortcuts delete confirmation window. Without it, listener install, open/quit/restart actions, shortcut generation, and manual copy-name cleanup all work. Authorization lives in **System Settings → Privacy & Security → Accessibility**. TCC binds the grant to the code signature (cdhash); TapLaunch uses local ad-hoc signing, so each rebuild invalidates the old grant. This is a known limitation of the development build, not a functional defect.

### Background Tasks and Notifications

- The app registers `local.taplaunch.helper` in the current GUI session with `launchctl bootstrap gui/<uid> <plist>`, verifies it with `launchctl print`, and removes it with `launchctl bootout` when the last button is deleted.
- macOS Background Task Management notifies once when a new background item is registered; after that, unchanged service files/binary do not repeat it.
- No helper process stays resident: when idle, `launchctl print` shows `state = not running`, and it starts briefly only when the iCloud folder changes.

### Signing and Distribution

`scripts/app.sh` uses `codesign --force --sign -` for ad-hoc signing and validates with `--verify --deep --strict`. `scripts/dmg.sh` verifies the app signature, creates a `UDZO` DMG, and checks it with `hdiutil verify`. Ad-hoc signing is not Developer ID and is not notarized, so a downloaded copy needs manual approval in System Settings on first launch. The next step for broad public distribution is Developer ID signing plus notarization.

## 11. Localization

- The app UI defaults to **English** and can switch to **Simplified Chinese** from the language picker in the bottom of the sidebar (`English | 简体中文`). The choice is stored in `UserDefaults` under `TapLaunchLanguage`; no system language change is required.
- Localization lives in `app/Localization.swift`: English source strings are keys and the Chinese table maps them. Missing keys fall back to English.
- Newly generated shortcut names follow the selected UI language. Existing shortcuts keep working because trigger IDs and the `TapLaunch · ` prefix do not depend on language.
- Helper diagnostics follow the same saved language preference (English by default); build scripts are English.
- Documentation: English is the default under `docs/`, with Chinese translations under `docs/zh-CN/`; the main README links to `README.zh-CN.md`.

## 12. Verified Behavior and Tests

- **Engine smoke test** (`tests/AppSmoke.swift`): independent/grouped shortcut paths, install, repair, skip, pause, resume, uninstall, shared helper stability, and legacy toggle migration. Tests use a temporary home and a unique launchd label, never real buttons.
- **Cleanup matching test** (`tests/Cleanup.swift`): orphan shortcuts, numeric duplicate suffixes, shared exports, unrelated-name filtering.
- **Naming and localization test** (`tests/Names.swift`): English default and Chinese shortcut names, group naming, system character replacement, and length limits.
- **Protocol and concurrency test** (`tests/check.sh`): action plans, config rejection, invalid action IDs, concurrent deduplication, and plist format.
- **Real launchd verification** (development, temp directory): `WatchPaths` can fire at registration and is skipped by `.stamp`; a valid write produces one event; concurrent invocations for one button accept only one. The shared helper's folder watch was also verified with a real `launchd` job in a temporary home: modifying a trigger wakes the helper and writes the button log.
- **Shortcuts**: signed copies were imported and executed on device; iPhone import still requires the user to tap **Add Shortcut** once.

## 13. Related Documentation

- [Development](DEVELOPMENT.md) — build, test, extend, and release.
- [Landscape](LANDSCAPE.md) — comparisons and positioning.
- [Wake Options and Limits](WAKE_OPTIONS.md) — sleep, power-off, and keeping a Mac reachable.
- [简体中文：架构与实现原理](zh-CN/ARCHITECTURE.md)
