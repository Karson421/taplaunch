# Development Guide

For people continuing work on TapLaunch. Read the [README](../README.md) and [Architecture](ARCHITECTURE.md) first, then follow the build, test, and release workflow here. 中文版：[开发指南](zh-CN/DEVELOPMENT.md).

## 1. Requirements

- macOS 14 or later (current development verified on macOS 26 / Apple Silicon).
- Swift toolchain: Xcode Command Line Tools are enough (`swiftc`, `swift`, `codesign`, `iconutil`, `hdiutil`, `plutil`, `launchctl`, and `shortcuts` are all system tools).
- No Xcode project, CocoaPods, SwiftPM, or third-party packages.
- Full UI testing needs a logged-in graphical session; command-line tests can run from a terminal in that session.

## 2. Core Development Constraints

Treat these as project boundaries; do not silently break them:

1. **Zero resident process**
   - Do not add a daemon, menu bar resident, polling loop, or `KeepAlive` helper.
   - Listening relies only on macOS `launchd` `WatchPaths` launching on demand.
   - The configuration app quits when its last window closes (`applicationShouldTerminateAfterLastWindowClosed`).
2. **One shared helper and one LaunchAgent**
   - All buttons share `local.taplaunch.helper` / `TapLaunch Helper`; per-button `.stamp` files distinguish actions.
   - Do not split buttons back into separate LaunchAgents; that repeatedly triggers macOS background-activity notifications.
   - `ensureHelperBinary()` and `ensureSharedHelper()` write only when content changes. Never rewrite the plist/helper unconditionally.
3. **The helper trusts only the local whitelist**
   - Trigger file contents must never become commands, arguments, or scripts; read metadata only with `lstat`.
   - Validate action IDs and Bundle IDs strictly; keep the action whitelist in local `config.json`.
4. **No force-kill**
   - Quit and restart use `NSRunningApplication.terminate()` and other graceful termination paths. Do not use `kill -9` or `pkill`.
   - Restart waits at most 20 seconds, then records an error; never pretend success.
5. **Native Swift, zero third-party dependencies, zero telemetry**
   - Prefer system frameworks and tools.
   - Do not add network services, accounts, or analytics.
6. **Idempotent and recoverable**
   - Install, repair, pause, resume, and remove must be safe to repeat.
   - Lint plists with `plutil -lint` before registration and verify with `launchctl print` afterward.
   - On failure, restore previous config, trigger file, and plist so a button is never half-installed.
7. **Tests must not touch real buttons**
   - Engine tests must use a temporary `home` directory and a **unique `helperLabel`**.
   - Reason: launchd labels in `gui/<uid>` are global. A test that uses the default label can boot out the real installed helper.
8. **Keep English as the default language**
   - UI strings use `L("English source string")` / `Lf("... %d ...", args)` from `app/Localization.swift`.
   - Every new UI string needs a Simplified Chinese entry in the `zh` table. Keep the English source as the key; missing keys fall back to English.
   - Do not bake Chinese strings directly into SwiftUI views or engine errors.
   - Generated shortcut action names come from `ButtonSpec.operation` and follow the active language; the `TapLaunch · ` prefix must stay language-independent.

## 3. Directory and Code Map

| Path | Responsibility |
| --- | --- |
| `app/TapLaunch.swift` | App entry, Dashboard state, sidebar, button editor, logs, alerts, language picker. |
| `app/Setup.swift` | First-run setup: app selection, one-per-app or grouped creation, shortcut import list. |
| `app/Cleanup.swift` | Leftover shortcut cleanup, Accessibility prompts, test locate. |
| `app/ShortcutMenu.swift` | Accessibility automation of the Shortcuts app: locate a card and open the system delete confirmation. |
| `app/ShortcutLibrary.swift` | Parses `shortcuts list`; matches exported names / brand prefix. |
| `app/Localization.swift` | `AppLanguage`, `L10n`, `L()` / `Lf()` helpers, and the English→Simplified Chinese table. |
| `app/Engine.swift` | Local install engine: config encoding, shared helper/LaunchAgent management, legacy migration, shortcut signing, shortcut naming. |
| `app/Theme.swift` | Colors, mode option data, shared card/button/header components. |
| `handler/phase0.swift` | `TapLaunch Helper` source: config loading, metadata checks, locks/debounce, execution, logging. |
| `scripts/app.sh` | Full build: app, helper, shortcut generator, icon, ad-hoc signing, replace `dist/TapLaunch.app`. |
| `scripts/dmg.sh` | Verify signature and create `dist/TapLaunch.dmg`. |
| `scripts/build.sh` | Build only the CLI helper to `.build/probe` and copy the example config for CLI tests. |
| `scripts/shortcut.swift` | Reads `shortcuts/template.plist` and generates a parameterized `.shortcut`. |
| `scripts/icon.swift` | Programmatically generates the app icon assets (keeps the project's existing icon). |
| `shortcuts/template.plist` | Native Shortcuts template (random number + overwrite Save File). |
| `tests/` | Engine smoke, cleanup matching, naming/localization, protocol/concurrency tests, and legacy prototype scripts. |

Build artifacts go in `.build/` and `dist/`, both ignored by `.gitignore`.

## 4. Build Workflow

### 4.1 Build the App

```bash
scripts/app.sh
```

The script:

1. Compiles with `swiftc -O -whole-module-optimization -target <arch>-apple-macosx14.0`:
   - `app/*.swift` → `TapLaunch.app/Contents/MacOS/TapLaunch` (includes `Localization.swift`)
   - `handler/phase0.swift` → `TapLaunch.app/Contents/Resources/TapLaunch Helper`
   - `scripts/shortcut.swift` → `TapLaunch.app/Contents/Resources/generate`
2. Strips symbols with `strip -rSTx`.
3. Copies `shortcuts/template.plist`.
4. Runs `scripts/icon.swift` and `iconutil` to create `AppIcon.icns`.
5. Writes `Info.plist`; version fields are currently in `scripts/app.sh` (`CFBundleShortVersionString` / `CFBundleVersion`).
6. Ad-hoc signs the executables and app with `codesign --force --sign -`, then verifies with `codesign --verify --deep --strict`.
7. Atomically replaces `dist/TapLaunch.app`.

### 4.2 Build the DMG

```bash
scripts/dmg.sh
```

Verifies `dist/TapLaunch.app`, stages it with an `/Applications` symlink, creates `dist/TapLaunch.dmg` with `hdiutil create -format UDZO`, and runs `hdiutil verify`.

### 4.3 Build Only the CLI Prototype Helper

```bash
scripts/build.sh
```

Produces `.build/probe` and copies `config.example.json` to `.build/config.json`. Legacy CLI tests (`tests/check.sh`, `tests/watch.sh`, `tests/open-close.sh`, `tests/metadata.sh`, `tests/shortcut.sh`, `scripts/chrome-test.sh`) use this path.

## 5. Test Workflow

### 5.1 Engine Smoke Test (run after engine changes)

```bash
scripts/app.sh
swiftc -module-cache-path .build/modules -enable-bare-slash-regex \
  app/Localization.swift app/Engine.swift tests/AppSmoke.swift -o .build/smoke
.build/smoke
```

It registers a real LaunchAgent with a unique label in a temporary home and covers:

- trigger files, plists, and shortcut paths for separate and grouped buttons;
- install, reinstall, pause, resume, uninstall;
- legacy Toggle migration;
- helper skip behavior;
- editing a button does not rewrite the shared helper plist.

### 5.2 Cleanup Matching Test

```bash
swiftc -module-cache-path .build/modules -enable-bare-slash-regex \
  app/Localization.swift app/Engine.swift app/ShortcutLibrary.swift tests/Cleanup.swift -o .build/test-cleanup
.build/test-cleanup
```

Validates orphan shortcuts, numeric duplicate suffixes, shared exports, and unrelated-name filtering.

### 5.3 Naming, Localization, and Shortcut Template Tests

```bash
swiftc -module-cache-path .build/modules -enable-bare-slash-regex \
  app/Localization.swift app/Engine.swift tests/Names.swift -o .build/names
.build/names

tests/shortcut.sh
```

`tests/Names.swift` checks both English default and Chinese shortcut names, group naming, character replacement, and length limits. `tests/shortcut.sh` generates a temporary unsigned `.shortcut` and validates destination path, overwrite flag, and random-number input binding.

### 5.4 Config Validation and Concurrency

```bash
tests/check.sh
```

Uses `.build/probe` and `config.example.json` to test `plan`, `generate`, invalid action rejection, 12-way concurrent deduplication, disabled state, and config validation. Everything runs in a temp directory; no services are registered.

### 5.5 Prototype launchd Tests (optional; register temporary jobs)

These use the legacy prototype and register temporary labels in `gui/<uid>`, cleaning up on exit. macOS may show background-activity notices while they run:

```bash
tests/watch.sh       # 3 simulated services, ~30–60s; registration suppression, parallel isolation, uninstall isolation
tests/open-close.sh  # compiles and registers a fixture app; quit → open → quit
```

`tests/metadata.sh <existing-iCloud-file>` checks that launchd can read file metadata without modifying or reading contents.

### 5.6 Test Isolation Rules

For new tests:

```swift
let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let label = "local.taplaunch.helper.test." + UUID().uuidString.lowercased()
let engine = Engine(home: root,
                    resources: URL(fileURLWithPath: "dist/TapLaunch.app/Contents/Resources"),
                    helperLabel: label)
defer {
    try? engine.remove(button)
    try? FileManager.default.removeItem(at: root)
}
```

- Never use default `Engine()` values for install/uninstall in tests.
- After tests, check `launchctl list | grep taplaunch` for leftover temporary labels.
- When testing on a Mac with TapLaunch already installed, keep test labels unique.

## 6. Change and Extension Guide

### 6.1 Add an Action Mode

1. Add the mode in `handler/phase0.swift` (`Mode`, `Action.plan(running:)`, and execution); keep it whitelisted and graceful.
2. Update `ButtonSpec.valid`, `operation`, `shortcutName` in `app/Engine.swift`, and `modeOptions` in `app/Theme.swift` with localized name, description, icon, and color.
3. Update `app/Setup.swift`, `app/TapLaunch.swift` (mode cards and warnings), and `app/Localization.swift` translations.
4. Update `config.example.json`, tests, and both English and Chinese docs.
5. Run all tests and manually verify **Local Test** plus one real trigger.

Do not reintroduce an ambiguous Toggle mode; every button should express one clear action.

### 6.2 Change the Shortcut Template

`shortcuts/template.plist` is a tested native template. If changing it:

- Keep the random-number output bound to the save action's input (`WFInput.Value.OutputUUID` must match the random-number `UUID`);
- Keep the placeholder path `MuseWake/wake.txt`; `scripts/shortcut.swift` validates and replaces it with `TapLaunch/<id>.txt`;
- Run `tests/shortcut.sh` and `scripts/shortcut.sh --sign demo "TapLaunch Demo"`;
- Update `docs/ARCHITECTURE.md` and `docs/zh-CN/ARCHITECTURE.md`.

### 6.3 Change Background Registration

- Keep a single `local.taplaunch.helper` and plist; do not reintroduce per-button LaunchAgents.
- If the plist must change, update `Engine.helperJob(folder:)` and consider migration for existing installs.
- Any change to the helper executable looks like an updated background item to macOS; version it clearly and only write it when bytes differ.
- Verify with `plutil -lint`, `launchctl print gui/$(id -u)/local.taplaunch.helper`, and `launchctl list | grep taplaunch`.

### 6.4 Change the UI or Localization

- Colors and shared components live in `app/Theme.swift`; avoid scattering hard-coded colors.
- Main screen state lives in `Dashboard` (`app/TapLaunch.swift`). Keep `running = engine.helperActive() && engine.exists(engine.trigger(draft))` and check `saved?.enabled == false` before showing running status.
- Add every new UI string through `L()` / `Lf()` in `app/Localization.swift`. Run the key-coverage check or compare the `L()` calls with the `zh` table so Chinese never falls back unexpectedly.
- Language switching happens in the sidebar (`@AppStorage(L10n.defaultsKey)`); `Dashboard` is keyed by language so child views re-render immediately. Keep that behavior when refactoring views.
- Shortcut import/delete confirmations happen in system windows; never fake "completed" state in-app. Trust `launchctl`, files, and system return values.
- `scripts/icon.swift` preserves the existing project icon; do not redesign it without an explicit requirement.

## 7. Permissions and Signing Notes

- Current builds are ad-hoc signed; each `scripts/app.sh` changes the cdhash, so Accessibility must be removed and re-added for the current app.
- This does not affect open/quit/restart; it only affects auto-locate in **Delete and Open Shortcuts**.
- If changing auto-locate:
  - check `AXIsProcessTrusted()` first and guide the user to grant permission; never fail silently;
  - stop at the system delete confirmation and leave the final click to the user;
  - use **Clean up leftover shortcuts → Test auto-locate** and choose Cancel when the confirmation appears.
- A public release needs Developer ID signing and notarization; that also keeps Accessibility grants stable across upgrades.

## 8. Release Checklist

1. Bump `CFBundleShortVersionString` / `CFBundleVersion` in `scripts/app.sh`.
2. Run:
   ```bash
   scripts/app.sh
   scripts/dmg.sh
   ```
3. Run all automated tests in Section 5.
4. Verify:
   ```bash
   codesign --verify --deep --strict dist/TapLaunch.app
   hdiutil verify dist/TapLaunch.dmg
   ```
5. For GitHub Releases:
   ```bash
   git tag v0.5.0
   git push origin v0.5.0
   gh release create v0.5.0 dist/TapLaunch.dmg \
     --title "TapLaunch v0.5.0" \
     --notes "English-first UI with Simplified Chinese switch; bilingual documentation; zero-resident shared helper."
   ```
6. State build limits: the prebuilt DMG is for the current architecture (Apple Silicon) and ad-hoc signed, not notarized; users on other architectures or needing stable Accessibility should build from source.
7. Never commit `dist/`, `.build/`, `.DS_Store`, `*.shortcut`, local `config.json`, or local development notes (see `.gitignore`).

## 9. Debugging Cheat Sheet

```bash
# Is the shared helper loaded, and has it run?
launchctl print gui/$(id -u)/local.taplaunch.helper

# All TapLaunch launchd jobs
launchctl list | grep -i taplaunch

# Button config and logs
cat "$HOME/Library/Application Support/TapLaunch/<id>/config.json"
tail -n 30 "$HOME/Library/Application Support/TapLaunch/<id>/events.log"
tail -n 30 "$HOME/Library/Application Support/TapLaunch/<id>/errors.log"

# Inspect trigger files
ls -l "$HOME/Library/Mobile Documents/iCloud~is~workflow~my~workflows/Documents/TapLaunch"

# Recent system background-activity notices (read-only)
/usr/bin/log show --last 15m --info \
  --predicate 'process == "BackgroundTaskManagementAgent" && eventMessage CONTAINS "Posting advisory"'
```

When idle, the helper shows `state = not running`; that is expected, not an installation failure.

## 10. Local Notes and Repository Boundaries

These files/directories are local planning/experiment notes or build outputs, excluded by `.gitignore`:

- `PLAN.md`, `DEV-BRIEF.md`: early planning and handoff notes.
- `docs/phase0-experiment.md`, `docs/power-wake.md`, `docs/competitors.md`, `docs/remote-control-landscape.md`: raw local experiment/research notes; the public versions are `docs/ARCHITECTURE.md`, `docs/LANDSCAPE.md`, and `docs/WAKE_OPTIONS.md` (with Chinese copies under `docs/zh-CN/`).
- `.build/`, `dist/`, `*.shortcut`, `*.log`, `config.json`, `.DS_Store`.

Keep new local notes in ignored paths or extend `.gitignore`; do not mix personal development records into the public repository.
