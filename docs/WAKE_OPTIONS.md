# Mac Sleep, Wake, and TapLaunch's Limits

TapLaunch can trigger Mac apps only when the **Mac is already awake, the user is logged into a graphical session, it is online, and iCloud Drive is syncing**. To stay reachable while you are away, first separate three states:

| State | Can TapLaunch trigger? | Notes |
| --- | --- | --- |
| Locked screen, system awake (logged in) | Usually yes | The `launchd` user session is still running, so app actions usually execute; foreground behavior depends on macOS and the lock state. Verify on your setup. |
| System sleep (lid closed or idle sleep) | No | iCloud files do not arrive while asleep. iCloud may catch up after wake, but TapLaunch filters triggers by time window, so it is not a reliable sleep-wake mechanism. |
| Powered off | No | No network signal can cause a powered-off Mac to run app actions unless you combine scheduled power-on or a smart plug. |

**TapLaunch is not a Wake-on-LAN tool and cannot power on a Mac.** It only executes locally whitelisted actions once the Mac is already available. 中文版：[睡眠、唤醒与边界](zh-CN/WAKE_OPTIONS.md).

## Common Ways to Keep a Mac Reachable

### 1. Prevent the Mac from sleeping (most reliable)

- macOS settings: prevent automatic sleep while connected to power, or use Amphetamine / `caffeinate` to keep the Mac awake as needed.
- Pros: iCloud sync, TapLaunch, remote desktop, and SSH all remain available.
- Cons: power use and heat; for a laptop kept plugged in, enable Optimized Battery Charging and watch temperature.

Good for: a plugged-in MacBook acting as an always-on AI agent host, or an always-on Mac mini / iMac.

### 2. Wake-on-LAN (wake from sleep on the same LAN)

- Enable "Wake for network access" in macOS (battery/power options on Apple Silicon laptops; energy settings on desktops).
- From iPhone, use a WoL-capable app or a LAN device to send a magic packet to the Mac's MAC address.
- Limits: wakes only from **sleep**, not from power-off; usually requires the same LAN and depends on the router/sleep proxy; Wi-Fi wake reliability varies by environment.
- After wake, the Mac must stay awake long enough to receive iCloud sync and run the TapLaunch action.

### 3. An Always-On Home Device Relay (wake from sleep over the internet)

Wake-on-LAN magic packets do not travel directly across the public internet or most VPN tunnels. If you really need to wake a sleeping Mac from outside the home, keep an always-on device at home (an old computer, Raspberry Pi, or WoL-capable router):

- Connect the phone to the home device through a VPN/mesh tool;
- Let the home device send the WoL packet on the local network to wake the Mac;
- Then trigger app actions or connect via remote desktop.

This adds hardware and network maintenance; TapLaunch does not include this part.

### 4. Scheduled Wake / Power-On (`pmset`)

macOS still provides scheduled power commands:

```bash
# Wake or power on at 08:00 every day (needs admin; adjust to your schedule)
sudo pmset repeat wakeorpoweron MTWRFSU 08:00:00

# View the current schedule
pmset -g sched

# Cancel
sudo pmset repeat cancel
```

Good for a regular routine when you want the Mac to sleep at night to save power. Notes: more reliable on power; a FileVault Mac stops at the unlock screen after power-on, and the user `launchd` session and iCloud sync are unavailable until login.

### 5. Smart Plug (some desktops only)

A Mac mini or similar desktop that supports "start up automatically after a power failure" can be power-cycled with a smart plug; MacBooks have batteries and do not power off when the plug cuts power, so this does not apply. TapLaunch still cannot run before login.

## Recommended Combinations

- **Plugged in, always reachable first**: option 1 (prevent automatic sleep), optionally combined with option 4 for scheduled overnight sleep.
- **Save power and accept occasional delay**: option 4 schedule + option 2 LAN WoL, then let TapLaunch handle app-level recovery.
- **Truly wake a sleeping Mac from outside home**: option 3, an always-on home relay for WoL. TapLaunch still handles only post-wake app actions, not power management.

## Relationship to TapLaunch

If the Mac is asleep or off, tapping a TapLaunch shortcut on iPhone will not take effect immediately. The iCloud file may sync later when the Mac wakes, but the helper accepts only events with a recent modification time (a few minutes), so old file changes are usually skipped. Do not treat TapLaunch as a reliable "remote power-on / sleep wake" solution.

For remote power-on or wake, use the power options above, then make sure the Mac is awake, logged in, online, and syncing iCloud Drive before relying on TapLaunch to relaunch your AI assistant or other apps.
