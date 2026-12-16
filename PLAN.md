# Mac Remote: plan

Control my MacBook from my phone, from anywhere: lock it, change volume and brightness, toggle Wi-Fi and Bluetooth and the other Control Center settings, and see their live state. Later, wake it and keep it awake even when it's asleep with the lid closed somewhere else (stretch goal below). No third-party apps on either device. Everything here is built by us.

The Mac is a 13" MacBook Pro, M2 (Mac14,7), on macOS 26.5.

## Decisions

| Question | Answer |
|---|---|
| Phone side | A web app, added to the iPhone home screen. Behind a login. |
| Also from Control Center | Yes, as a second page of iPhone Control Center buttons. Each button is an iOS shortcut that calls the same API as the web app with "Get Contents of URL" and a token. Built-in Shortcuts only, no extra app. |
| Screen sharing | No. |
| Mac controlling the phone | Dropped. |
| Where the web app lives | On a relay server, not on the Mac: a Cloudflare Worker with one Durable Object. See "Why a relay". |
| Wi-Fi | Only "off for 5, 15 or 60 minutes". A detached process turns it back on, so the Mac can't be cut off for good. |
| Mac side | A Swift menu bar app (same Swift Package + `build.sh` setup as the other tools in `laptop-tools/`). |
| First version | Assumes the Mac is awake with the lid open. Waking it from sleep is a stretch goal. |
| What the Mac may run | A fixed list of commands. The relay can never send arbitrary shell commands, so someone who breaks into the relay can only press the same buttons I can. |

## Why a relay

A local API on the Mac only answers while the Mac is awake and on a network the phone can reach. From far away that means port forwarding or a VPN app, and a sleeping Mac answers nothing, so the phone couldn't even say "offline".

So the Mac opens an outbound connection to a server I host, and the phone talks to that server:

```
phone web app ----------- WebSocket, passkey session --+
Control Center shortcut - HTTPS, Bearer token ---------+
                                                       v
                     Cloudflare Worker + one Durable Object ("the Mac")
                                                       ^
                                                       |  outbound WebSocket, Mac token
                                         Mac menu bar app (Mac Remote.app)
```

- No open ports on the Mac or the home router. Works on any network.
- The Durable Object keeps the last state the Mac reported, so the phone always shows something: "online, 71%" or "offline, last seen 14:02".
- The Mac and the phone each hold a WebSocket to the same object. A tap on the phone goes straight down the Mac's socket, and every state change goes straight up to the phone.
- The Mac pings every 20 s. The object answers pings without waking up, and counts the Mac as offline after 60 s without a ping or message. Before sleeping, the Mac says so and closes the socket.
- A command sent while the Mac is offline fails right away with "Mac is offline". There's no queue in the first version.

Code: `relay/` (Worker, Durable Object and the phone page in `relay/public`). Design notes for the page: `relay/DESIGN.md`.

## Login and security

- Phone login: a passkey (Face ID). One user, me. Registering a passkey needs the setup code (a Worker secret); once one passkey exists, adding another also needs a signed-in session.
- Sessions: random token in a `__Host-` cookie (Secure, HttpOnly, SameSite=Strict), 30 days, stored hashed.
- Requests from the page must carry this site's Origin; that covers the phone WebSocket too.
- Control Center shortcuts: a separate long random token per shortcut set, made and revoked on the page, stored hashed. It can only read state and send commands.
- Mac to relay: its own token (Worker secret `MAC_TOKEN`). On the Mac it's in `~/Library/Application Support/Mac Remote/config.json`, readable only by me. (Not the Keychain: the app and `mr` are unsigned separate binaries, so the Keychain would prompt after every rebuild.)
- The Worker checks every command against the fixed list in `relay/src/commands.ts`, and the Mac checks it again when decoding.

## Controls

Each control has a way to set it and a way to read it back (for live state). "Root" means it goes through the helper.

| Control | Set | Read |
|---|---|---|
| Lock screen | Private `SACLockScreenImmediate` (login.framework), or `pmset displaysleepnow` with "require password immediately" | `CGSessionCopyCurrentDictionary` → `CGSSessionScreenIsLocked` |
| Screen saver | `SACScreenSaverStartNow` / `SACScreenSaverStopNow` in the private login framework (locks after the "require password" delay in Lock Screen settings) | n/a |
| Screen off | `pmset displaysleepnow` (Mac stays awake and online) | n/a |
| Sleep now | `pmset sleepnow` | n/a (Mac goes offline) |
| Volume, mute | CoreAudio on the default output device | CoreAudio, with a listener so changes made on the Mac show up too |
| Output and input device | CoreAudio default output/input device; for a paired Bluetooth device that isn't connected, IOBluetooth `openConnection` first, then wait for it to appear | CoreAudio device list, plus IOBluetooth paired audio devices |
| Display brightness | Private DisplayServices `DisplayServicesSetBrightness` | `DisplayServicesGetBrightness` |
| Keyboard backlight | Private CoreBrightness `KeyboardBrightnessClient` | same |
| Wi-Fi on/off | CoreWLAN `CWInterface.setPower` | CoreWLAN, plus current network name |
| Bluetooth on/off | Private `IOBluetoothPreferenceSetControllerPowerState` | `IOBluetoothPreferenceGetControllerPowerState` |
| Dark mode | Private SkyLight `SLSSetAppearanceThemeLegacy` | `defaults read -g AppleInterfaceStyle` / `NSApp.effectiveAppearance` |
| Night Shift | Private CoreBrightness `CBBlueLightClient` | same |
| Do Not Disturb / Focus | Run a macOS shortcut with `shortcuts run` (no public API to set Focus) | Read `~/Library/DoNotDisturb/DB/Assertions.json` (needs Full Disk Access) |
| Low Power Mode | Root: `pmset -a lowpowermode 1` | `ProcessInfo.isLowPowerModeEnabled` |
| Media play/pause/next | Private MediaRemote `MRMediaRemoteSendCommand` | Now-playing title (private MediaRemote, best effort) |
| Battery | n/a | IOKit power sources: %, charging, time left |
| Keep awake (lid open) | IOKit power assertion, like `caffeinate` | whether our assertion is held |
| Dismiss notifications | Find each `AXNotificationCenter…` element in Notification Center's window (Accessibility) and drag it off to the right with synthetic mouse events, which keeps it in Notification Center. Its Close action deletes it, so that's only the fallback for one that won't move. Needs the Accessibility permission | App names of the notifications on screen, from the same elements, checked every 0.4 s |
| Message on screen | Mac Remote's own centered overlay window (`message`, `holdMessage`, `hideMessage`) | whether the card is up |
| Restart, shut down | AppleScript to System Events (asks apps to save) | n/a |

Wi-Fi off is a trap: if Wi-Fi is the only connection, turning it off cuts the Mac off from the relay and it can't be turned back on remotely. The plan is to refuse "Wi-Fi off" unless another network (Ethernet, iPhone USB) is up, or to accept it only as "Wi-Fi off for N minutes" with the Mac turning it back on by itself.

Lock needs the Accessibility permission if we end up simulating Ctrl-Cmd-Q, so the private call is preferred.

## First version: Mac awake, lid open

The first version assumes the Mac is awake with the lid open and online (Wi-Fi, Ethernet or a hotspot). The phone can be on any network, cellular included. If the Mac goes to sleep, the phone shows "offline, last seen at …" and the last known state.

"Keep awake" in this version is a normal power assertion (what `caffeinate` does): it stops idle sleep while the lid is open and needs no root.

## Stretch goal: wake it and keep it awake from far away

For later, past the first version. A sleeping Mac's CPU is off, so none of our code runs and nothing on the Mac can hear the relay. Only the lid, keyboard, power button, a timer, plugging in the charger, a paired Bluetooth keyboard nearby, and the Wi-Fi chip (for a small set of packets macOS sets up before sleeping) can wake it. Disabling SIP or patching macOS doesn't add a wake button, because that choice happens in hardware while the code is off.

Approaches, roughly from least to most work:

1. **Stay reachable: never sleep.** `sudo pmset -a disablesleep 1` keeps the Mac awake with the lid closed and the screen off, on battery. No repeated wakes; instead a steady slow drain. Commands are instant and live state keeps working. Turned on by hand before leaving, or automatically when unplugged. Needs safety limits because a closed awake laptop in a bag gets hot: an end time, a battery floor (say 20%), off on thermal pressure, off after a restart. First step: measure the drain on this M2 with the lid closed and screen off.
2. **Scheduled dark wakes.** Before sleeping, a root helper books the next wake with `pmset schedule wake "<time>"`. On each wake it checks in with the relay once; if "wake up" is waiting it switches to stay-reachable mode, otherwise it books the next wake and lets the Mac sleep. Latency equals the interval (maybe 5 minutes), and each wake costs battery. To verify: do the wakes fire with the lid closed on battery after hours in deep standby (`standby 1`), does a launchd daemon get to run during a dark wake, does the network come up long enough for one HTTPS request, and what does an overnight run cost in battery. `pmset repeat` allows only one repeating event, so each wake books the next.
3. **Apple push notifications.** The Wi-Fi chip keeps Apple's push connection alive during sleep, which is how iMessage and Find My reach a sleeping Mac. Third-party apps receive pushes too, but developers report the app only runs once the Mac is woken by hand (developer.apple.com/forums/thread/829104). Needs the $99/year Apple Developer account. Probably doesn't work, but cheap to test once there's an account.
4. **Our own offloaded connection (SIP off).** XNU has a private socket option, `TCP_KEEPALIVE_OFFLOAD` (0x211 in `bsd/netinet/tcp.h`), that hands a TCP connection's keepalives to the Wi-Fi firmware, the mechanism Apple's push daemon uses. If the Mac app's connection to the relay could use it, a command from the phone would wake the Mac instantly. Unknown: whether the kernel only allows it for Apple's own processes. First step: read the `setsockopt` handling in `bsd/netinet/tcp_usrreq.c` (no changes to the Mac). If it is gated by an entitlement, using it means turning off System Integrity Protection and code-signing enforcement on this laptop to give our app a private entitlement, which weakens its security and breaks some things (iPhone apps on the Mac, some DRM video).
5. **Wake on LAN from a device at home.** `womp` is on, but magic packets only work from the same local network, and over Wi-Fi only when "Wake for network access" allows it on battery. Needs an always-on device at home that the relay can tell to send the packet. Only helps when the laptop is at home.

If any of these lands, the plan grows a root helper (launchd daemon talking to the menu bar app over XPC) for `disablesleep`, `lowpowermode`, booking wakes and the check-ins, since it has to run when no user app is.

## Pieces to build (first version)

1. **Controls library + CLI.** A Swift library that reads and sets every control in the table, and a small `mr` command line tool to test each one by hand.
2. **Mac menu bar app.** Uses the library, holds a WebSocket to the relay, sends state when it changes (checked every second). The menu shows connection status and the last command. Changes from the phone appear in an overlay card at the top right of the screen, in the same style as the phone page (`relay/DESIGN.md`); lock, sleep, screen off and starting the screen saver don't, since the screen goes away.
3. **Low Power Mode permission.** `pmset -a lowpowermode` needs root. In the first version a sudoers rule installed once allows exactly `/usr/bin/pmset -a lowpowermode 0` and `1` for my user, nothing else.
4. **Relay.** Mac WebSocket, phone WebSocket, HTTP API for Shortcuts, passkey login, token management.
5. **Phone web app.** One screen of tiles in the layout of Control Center: sliders for volume and brightness, toggles for the rest, the "last seen" line. Installable to the home screen.
6. **Control Center page.** A set of iOS shortcuts, one per button, and short instructions for adding them as Control Center controls.

## Open questions

- Do Not Disturb / Focus, output device switching and now-playing title aren't built yet.

## Code

- `relay/`: a Cloudflare Worker with one Durable Object. Serves the phone page, handles passkey sign-in, and passes commands and state between the phone and the Mac over WebSockets.
- `Sources/MacRemote`: the menu bar app. Keeps a WebSocket open to the relay, runs commands, sends state when it changes. Each change from the phone that the screen can show (volume, brightness, keyboard light, the toggles, media keys) also appears in a small card at the top right of the screen. Messages from the phone appear in a large card in the middle.
- `Sources/MacControls` and `Sources/mr`: the code that reads and sets each control, and a command line tool for trying them.

## Setup

1. Deploy the relay and set its two secrets:
   ```
   cd relay && npm install && npx wrangler deploy
   openssl rand -base64 32 | tr -d '\n' | npx wrangler secret put MAC_TOKEN
   npx wrangler secret put SETUP_CODE
   ```
2. Build and install the Mac app, then pair it (the token goes in on stdin so it stays out of shell history):
   ```
   ./build.sh --install
   build/mr pair https://mac-remote.<your-subdomain>.workers.dev   # paste MAC_TOKEN, press Return
   ```
   Then pick Reconnect in the menu, and Open at Login if you want it.
3. For Low Power Mode, allow exactly that one `pmset` command without a password: `scripts/install-sudoers.sh`.
   For dismissing notifications, turn on Mac Remote in System Settings, Privacy & Security, Accessibility. The first dismiss asks for it.
4. On the iPhone, open the relay URL in Safari, enter the setup code, and create a passkey. Share, then Add to Home Screen.

## Control Center buttons

On the page, open "Control Center shortcuts" and make a token. For each button, make a shortcut with one "Get Contents of URL" action:

- URL: `https://<relay>/api/command`
- Method: POST
- Header: `Authorization` = `Bearer <token>`
- Request body (JSON), one of:
  - `{"action":"lock"}`, `{"action":"sleep"}`, and `{"action":"screenSaver","value":true}` or `{"action":"displayOff","value":true}`. Turning those two back off wakes the screen, which needs a fresh passkey check, so only the phone page can do it
  - `{"action":"darkMode","value":"toggle"}` (also `nightShift`, `bluetooth`, `lowPowerMode`, `keepAwake`, `mute`; or `true`/`false`)
  - `{"action":"volume","delta":0.1}`, `{"action":"brightness","value":0.5}` (also `keyboardBrightness`)
  - `{"action":"media","value":"toggle"}` (`play`, `pause`, `next`, `previous`)
  - `{"action":"wifiOffFor","value":15}` (minutes, 1 to 240; Wi-Fi comes back on by itself)

Then add each shortcut to Control Center: edit Control Center, Add a Control, Shortcuts, pick the shortcut.

## Testing

- `build/mr` prints every control's state; `build/mr brightness 0.5` sets one.
- `cd relay && npx wrangler dev` with a `.dev.vars` holding `MAC_TOKEN` and `SETUP_CODE`, point the Mac app at it with `mr pair http://localhost:8787`, then `node test/e2e.mjs`. The test registers a passkey with a software authenticator, so clear `.wrangler/state` between runs.
