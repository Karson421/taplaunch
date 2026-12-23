# Where TapLaunch Fits

> Research date: December 2026. Products and prices change; this comparison explains design trade-offs, not live buying advice. 中文版：[方案定位与对比](zh-CN/LANDSCAPE.md).

## One-Sentence Positioning

TapLaunch sits in the layer of **button-triggered Mac actions**: iPhone Shortcuts → the user's own iCloud Drive → macOS `launchd WatchPaths` → an on-demand local helper → whitelisted app actions. Its combination of traits is:

- **Zero resident process**: no TapLaunch daemon occupying memory on the Mac;
- **No iPhone app**: system Shortcuts work on the Home Screen, Lock Screen, or Action Button;
- **No server, account, or open port**: signals travel only through the user's own iCloud;
- **Narrow and focused**: only open / quit / restart pre-selected apps (optionally grouped), with a small security surface;
- **Simple setup**: pick apps and TapLaunch generates local configuration and signed shortcuts.

## Control Layers

| Layer | Capability | Examples | TapLaunch |
| --- | --- | --- | --- |
| 1. Button-triggered preset actions | One phone tap opens/quits/restarts a Mac app or runs a preset shortcut/macro | TapLaunch, Hyperduck, Keyboard Maestro Remote Trigger, Alfred Remote | **In this layer** |
| 2. System and media control | Lock, sleep, volume, brightness, media, presentation keys | BetterTouchTool, Stream Deck Mobile, Shortcuts | Possible future direction; not in v1 |
| 3. Full remote desktop | View and control the Mac screen, type, transfer files | Screens/VNC, Jump Desktop, TeamViewer, AnyDesk, RustDesk | Separate category; needs a resident agent |
| 4. Shell and files | SSH / Tailscale arbitrary commands, shared folders | iPhone Shortcuts Run Script Over SSH, Termius, Tailscale | Separate category; more power and more risk |
| 5. Content handoff | Links, clipboard, Handoff, AirDrop | Hyperduck, Universal Clipboard, AirDrop | Separate category |
| 6. Power wake | Make a sleeping or off Mac available | Wake-on-LAN, always-on home device, scheduled power, smart plug | Separate category; see [Wake Options](WAKE_OPTIONS.md) |

## How the Signal Reaches the Mac

| Transport | Works over internet | Resident process on Mac | Examples | Trade-off |
| --- | --- | --- | --- | --- |
| Same-LAN direct | No | Yes | Alfred Remote, VNC, Wake-on-LAN | Fails once you leave home |
| iCloud relay | Yes | Hyperduck yes; TapLaunch no | Hyperduck, TapLaunch | iCloud sync latency; needs iCloud Drive |
| Vendor cloud relay | Yes | Yes | TeamViewer, AnyDesk, Keyboard Maestro Remote Trigger | Account/subscription/trusting a vendor server |
| VPN mesh | Yes | Yes | Tailscale + SSH/VNC/file sharing | Configuration on both ends; VPN slot on phone |
| Port forwarding / public exposure | Yes | Yes | Router-forwarded SSH/VNC | High security risk; not recommended |

TapLaunch chooses iCloud Drive as a deliberate trade-off: zero resident process, no server, and remote usability in exchange for iCloud sync latency, "Optimize Storage" behavior, and no phone-side receipt.

## Closest Alternatives

### Hyperduck (Sindre Sorhus)

- Sends links/commands from iPhone/iPad through iCloud to run shortcuts on a Mac; works remotely; paid.
- Differences: requires an app on both ends and a running Mac helper; users build their own shortcuts on both sides. TapLaunch only handles app actions, but setup is more guided, buttons are generated automatically, and no Mac process stays resident.

### Keyboard Maestro Remote Trigger

- Any device can open a special URL to trigger a Mac macro; works remotely.
- Differences: requires purchasing Keyboard Maestro and a resident Mac app; goes through a vendor server; the documentation warns that anyone with the URL can trigger it. TapLaunch uses only iCloud under the same Apple ID and a local whitelist.

### Alfred Remote / BetterTouchTool Remote, etc.

- Remote-control Mac from the same Wi-Fi; can launch apps and run actions; requires an iPhone app and a resident Mac component.
- Differences: TapLaunch does not need the same Wi-Fi or an iPhone app, but supports a narrower set of whitelisted app actions.

### SSH / Tailscale / Remote Desktop

- Highest capability ceiling, but requires network configuration, security hardening, and resident remote services; remote desktop also consumes resources on the Mac.
- TapLaunch does not replace them: it solves only "tap once to open, quit, or restart a Mac app."

### DIY Precedents

- Public community posts use the same core mechanism (a Shortcut writing an iCloud file + `launchd WatchPaths` + a local script) to trigger Mac actions from a phone. That validates the route and also means the mechanism itself is not TapLaunch's exclusive idea. The value here is the complete configuration app, automatic generated/signed shortcuts, whitelist security model, shared helper, and full uninstall/cleanup flow.

## Honest Limitations

- Lower capability ceiling than Hyperduck, Keyboard Maestro, or SSH: no arbitrary input, scripts, or file transfer.
- No phone-side success receipt; iCloud delays are disclosed plainly.
- First-time setup requires tapping **Add Shortcut** once per shortcut in the system UI (Apple restriction) and choosing **Keep Downloaded** for the iCloud folder.
- The unnotarized development DMG requires manual Gatekeeper approval; rebuilds with ad-hoc signing reset Accessibility grants.
- Cannot wake a sleeping Mac or power on an off Mac.

## Possible Next Steps (by Fit)

1. **System action buttons**: lock, sleep, volume, brightness — still whitelisted preset actions without expanding the permission surface.
2. **Receipts**: evaluate whether a helper-written status file in iCloud hits TCC or sync side effects before offering phone-side "completed" feedback.
3. **Distribution**: Developer ID signing + notarization, universal architecture builds, release automation.
4. **More app actions**: "launch and wait until ready", "open a specific file or URL", still within the local whitelist.
5. **Accessibility and localization**: keep English default and Simplified Chinese switchable; improve VoiceOver and keyboard navigation.

Remote desktop and arbitrary command execution are intentionally out of scope: they are crowded, mature categories and would break the "zero resident + small security surface" trade-off.
