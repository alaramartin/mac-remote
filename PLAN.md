# Mac Remote: plan

Control my MacBook from my phone, from anywhere: lock it, change volume and brightness, toggle Wi-Fi and Bluetooth and the other Control Center settings, see their live state, and wake it up and keep it awake even when it's asleep with the lid closed somewhere else. No third-party apps on either device. Everything here is built by us.

The Mac is a 13" MacBook Pro, M2 (Mac14,7), on macOS 26.5.

## Decisions

| Question | Answer |
|---|---|
| Phone side | A web app, added to the iPhone home screen. Behind a login. |
| Also from Control Center | Yes, as a second page of iPhone Control Center buttons. Each button is an iOS shortcut that calls the same API as the web app with "Get Contents of URL" and a token. Built-in Shortcuts only, no extra app. |
| Screen sharing | No. |
| Mac controlling the phone | Dropped. |
| Where the web app lives | On a small always-on relay server, not on the Mac. See "Why a relay". |
| Mac side | A Swift menu bar app (same Swift Package + `build.sh` setup as the other tools in `laptop-tools/`), plus a small root helper for the settings that need root. |
| What the Mac may run | A fixed list of commands. The relay can never send arbitrary shell commands, so someone who breaks into the relay can only press the same buttons I can. |

## Why a relay

A local API on the Mac only answers while the Mac is awake and on a network the phone can reach. From far away that means port forwarding or a VPN app, and a sleeping Mac answers nothing, so the phone couldn't even say "asleep".

So the Mac opens an outbound connection to a server I host, and the phone talks to that server:

```
phone web app / Control Center shortcut
        |  HTTPS, logged in
        v
relay (Vercel: web app + API + small store)
        ^  outbound HTTPS from the Mac, long-poll
        |
Mac menu bar app  ---  root helper (pmset etc.)
```

- No open ports on the Mac or the home router. Works on any Wi-Fi.
- The relay keeps the last state the Mac reported, so the phone always shows something: "awake, volume 40%, Wi-Fi on" or "asleep since 14:02, battery 71%".
- Commands sent while the Mac is asleep wait in a queue and run on its next wake.
- The Mac long-polls the relay (a request that the server holds open about 25 s until there's a command), so commands land in under a second while it's awake. It posts its state whenever something changes.
- The phone page refreshes state every second or two while it's open (or over server-sent events).

Stack for the relay: Next.js on Vercel and a Redis store for state, the command queue and sessions. Open question below on whether Cloudflare Workers with Durable Objects fits better, because they hold real WebSockets.

## Login and security

- Phone login: a passkey (Face ID). One user, me. The first passkey gets registered with a one-time setup code printed by the Mac app; after that registration is closed.
- Control Center shortcuts: a separate long random token, stored in the shortcut, only allowed to call the command endpoints. Revocable from the web app.
- Mac to relay: its own device token, made at pairing time and kept in the Mac Keychain.
- Commands carry an expiry (say 2 minutes for "volume 30%", longer for "wake and stay awake") so an old queued command doesn't fire hours later.
- Every command is logged on both sides.

## Controls

Each control has a way to set it and a way to read it back (for live state). "Root" means it goes through the helper.

| Control | Set | Read |
|---|---|---|
| Lock screen | Private `SACLockScreenImmediate` (login.framework), or `pmset displaysleepnow` with "require password immediately" | `CGSessionCopyCurrentDictionary` → `CGSSessionScreenIsLocked` |
| Sleep now | `pmset sleepnow` | n/a (Mac goes offline) |
| Volume, mute | CoreAudio on the default output device | CoreAudio, with a listener so changes made on the Mac show up too |
| Output device | CoreAudio | CoreAudio |
| Display brightness | Private DisplayServices `DisplayServicesSetBrightness` | `DisplayServicesGetBrightness` |
| Keyboard backlight | Private CoreBrightness `KeyboardBrightnessClient` | same |
| Wi-Fi on/off | CoreWLAN `CWInterface.setPower` | CoreWLAN, plus current network name |
| Bluetooth on/off | Private `IOBluetoothPreferenceSetControllerPowerState` | `IOBluetoothPreferenceGetControllerPowerState` |
| Dark mode | AppleScript via System Events | `defaults read -g AppleInterfaceStyle` / `NSApp.effectiveAppearance` |
| Night Shift | Private CoreBrightness `CBBlueLightClient` | same |
| Do Not Disturb / Focus | Run a macOS shortcut with `shortcuts run` (no public API to set Focus) | Read `~/Library/DoNotDisturb/DB/Assertions.json` (needs Full Disk Access) |
| Low Power Mode | Root: `pmset -a lowpowermode 1` | `ProcessInfo.isLowPowerModeEnabled` |
| Media play/pause/next | Simulated media keys | Now-playing title (private MediaRemote, best effort) |
| Battery | n/a | IOKit power sources: %, charging, time left |
| Keep awake | Root: see below | `pmset -g` / power assertions |
| Restart, shut down | AppleScript to System Events (asks apps to save) | n/a |

Wi-Fi off is a trap: if Wi-Fi is the only connection, turning it off cuts the Mac off from the relay and it can't be turned back on remotely. The plan is to refuse "Wi-Fi off" unless another network (Ethernet, iPhone USB) is up, or to accept it only as "Wi-Fi off for N minutes" with the helper turning it back on by itself.

Lock needs the Accessibility permission if we end up simulating Ctrl-Cmd-Q, so the private call is preferred.

## Wake and keep awake

This is the hard part. There are two separate problems.

### Keeping it awake (straightforward)
- `caffeinate` style power assertions keep it awake with the lid open, but closing the lid on battery still sleeps the Mac.
- `sudo pmset -a disablesleep 1` keeps it awake with the lid closed, on battery, with no display. That goes through the root helper.
- Safety limits, because an awake Mac in a closed bag gets hot and drains: every "keep awake" has an end time, the helper turns it off by itself below a battery floor (say 20%) and when the Mac reports thermal pressure, and it's always off again after a restart.

### Waking it from sleep (needs testing)
A sleeping Mac has no running code of ours, so it can't hear the relay. Apple's own services (Find My, iMessage) can reach it during sleep, but third-party code can't use those paths. The options:

1. **Scheduled dark wakes (main plan).** Before sleeping, the helper books the next wake with `pmset schedule wake "<time>"`. On each wake the helper does one quick check-in with the relay: "anything for me?" If "wake and stay awake" is waiting, it takes over with `disablesleep` and the lid-closed awake mode above. If not, it books the next wake and lets the Mac sleep again. Latency is the check-in interval. Every 5 minutes is my first guess; the battery cost has to be measured. `pmset repeat` only allows one repeating event, which is why each wake books the next.
2. **Wake on LAN.** `womp` is on, but magic packets wake Macs reliably only over Ethernet, and the relay can't send packets into my home network anyway. It would need an always-on device at home. Not doing this unless option 1 fails.
3. **Apple push notifications.** macOS keeps a connection to Apple's push service during sleep (`tcpkeepalive` is on). Whether a silent push to our own app can wake the Mac is unknown, and it needs a paid Apple Developer account. A spike only if option 1's latency or battery cost turns out bad.

Things to verify before building on option 1 (spike 1):
- Do scheduled wakes fire with the lid closed on battery, in a bag? After hours of sleep the M2 goes into deeper standby (`standby 1`); do wakes still fire from there?
- During a dark wake (screen stays off), does a root launchd daemon get to run and does the network come up long enough for one HTTPS request?
- How much battery does one wake every 5, 10 and 15 minutes cost overnight?
- Can the helper switch a dark wake into a full awake state with the lid closed?

## Pieces to build

1. **Spike: wake and keep awake.** Small scripts plus a launchd daemon that logs each scheduled wake and pings a test endpoint. Run overnight on battery with the lid closed. Its results decide the wake design.
2. **Root helper.** A launchd daemon installed once (with an admin password prompt), talking to the menu bar app over XPC. Only knows a handful of commands: `disablesleep on/off`, `lowpowermode on/off`, `schedule next wake`, `sleep now`, and does the wake check-ins. Using a daemon rather than a sudoers rule, because it has to run during dark wakes when no user app is running.
3. **Mac menu bar app.** Reads and sets every control in the table, watches for changes, long-polls the relay, posts state. The menu shows connection status, pairing, and the command log.
4. **Relay.** API for the Mac (long-poll, post state), API for the phone (state, send command), passkey login, token management, command queue with expiries.
5. **Phone web app.** One screen of tiles in the layout of Control Center: sliders for volume and brightness, toggles for the rest, the "asleep since / last seen" line, and the wake and keep-awake buttons with their timers. Installable to the home screen.
6. **Control Center page.** A set of iOS shortcuts, one per button, and short instructions for adding them as Control Center controls.

## Open questions

- Relay host: Vercel + Redis (fits what I already use) or Cloudflare Workers + Durable Objects (real WebSockets, a single always-on object per Mac)?
- Check-in interval while asleep, and whether it changes with battery level (e.g. every 5 min on power, every 15 on battery).
- Which controls make the first version and which come later. Suggested first version: lock, sleep, volume, brightness, Wi-Fi, Bluetooth, battery, keep awake, wake.
- What the phone should show while a "wake" command is waiting for the Mac's next check-in (countdown to the next booked wake?).
