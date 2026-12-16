# Mac Remote

Control this Mac from your phone: brightness, volume, sound output and input (including connecting paired Bluetooth headphones and speakers), keyboard light, lock, screen saver, screen off, sleep, media keys, Wi-Fi, Bluetooth, Night Shift, dark mode, Low Power Mode and keep awake, with live state. You can also send the notifications on the Mac's screen to Notification Center, and type a message on the phone to show in the middle of it. Works from any network while the Mac is awake.

Three parts:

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
