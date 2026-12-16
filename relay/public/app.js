// Mac Remote phone page: passkey sign-in, then live controls over a WebSocket.

const app = document.getElementById("app");

const svg = (body) =>
  `<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${body}</svg>`;

const ICON = {
  sun: svg('<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/>'),
  speaker: svg('<path d="M4 9h4l5-4v14l-5-4H4z"/><path d="M16.5 8.5a5 5 0 0 1 0 7M19 6a8.5 8.5 0 0 1 0 12"/>'),
  muted: svg('<path d="M4 9h4l5-4v14l-5-4H4z"/><path d="M17 9l5 6M22 9l-5 6"/>'),
  keyboard: svg('<rect x="2.5" y="6" width="19" height="12" rx="2"/><path d="M6 10h.01M10 10h.01M14 10h.01M18 10h.01M7 14h10"/>'),
  lock: svg('<rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V8a4 4 0 0 1 8 0v3"/>'),
  screenOff: svg('<rect x="3" y="4" width="18" height="12" rx="1.5"/><path d="M8 20h8M4 3l16 16"/>'),
  saver: svg('<rect x="3" y="4" width="18" height="12" rx="1.5"/><path d="M8 20h8M6 12c2-4 4-4 6 0s4 4 6 0"/>'),
  moon: svg('<path d="M20 14.5A8 8 0 1 1 9.5 4a6.5 6.5 0 0 0 10.5 10.5z"/>'),
  prev: svg('<path d="M11 6l-6 6 6 6zM19 6l-6 6 6 6z" fill="currentColor"/>'),
  playPause: svg('<path d="M4 6l8 6-8 6z" fill="currentColor"/><path d="M15 6v12M20 6v12"/>'),
  next: svg('<path d="M5 6l6 6-6 6zM13 6l6 6-6 6z" fill="currentColor"/>'),
  wifi: svg('<path d="M2.5 9a14 14 0 0 1 19 0M5.5 12.5a9.5 9.5 0 0 1 13 0M8.5 16a5 5 0 0 1 7 0"/><path d="M12 19.5h.01"/>'),
  bluetooth: svg('<path d="M7 7l10 10-5 5V2l5 5L7 17"/>'),
  nightShift: svg('<path d="M3 17h18M6 17a6 6 0 0 1 12 0M12 5v2M5.6 9.6l1.4 1.4M18.4 9.6 17 11M7 21h10"/>'),
  dark: svg('<circle cx="12" cy="12" r="9"/><path d="M12 3a9 9 0 0 1 0 18z" fill="currentColor"/>'),
  lowPower: svg('<rect x="2.5" y="7" width="17" height="10" rx="2"/><path d="M22 10.5v3M5.5 10v4"/>'),
  output: svg('<rect x="6" y="2.5" width="12" height="19" rx="2"/><circle cx="12" cy="14" r="3.5"/><path d="M12 7h.01"/>'),
  mic: svg('<rect x="9" y="3" width="6" height="11" rx="3"/><path d="M5 11a7 7 0 0 0 14 0M12 18v3"/>'),
  arrow: svg('<path d="M4 12h16M14 6l6 6-6 6"/>'),
  close: svg('<path d="M6 6l12 12M18 6 6 18"/>'),
  message: svg('<path d="M4 5h16v11H9l-5 4z"/>'),
  hand: svg('<path d="M8 13V5.5a1.5 1.5 0 0 1 3 0V12M11 11V4.5a1.5 1.5 0 0 1 3 0V12M14 11.5V6a1.5 1.5 0 0 1 3 0v8a6 6 0 0 1-6 6h-.5a6 6 0 0 1-4.8-2.4L3.4 14.6a1.5 1.5 0 0 1 2.3-1.9L8 15"/>'),
  bellOff: svg('<path d="M6 16V11a6 6 0 0 1 9.3-5M18 10v6l1.5 2H6.5M10 21h4M3 3l18 18"/>'),
  awake: svg('<path d="M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/>'),
};

let state = null;       // last state the Mac reported
let online = false;
let lastSeen = null;
let socket = null;
let fault = "";
let armed = null;       // "sleep", "wifi", "output" or "input" while waiting for a second tap or a choice
let connecting = null;  // { name, timer } while a Bluetooth output connects
let dragging = null;    // slider being dragged, so incoming state doesn't fight the finger
let retry = 0;
let nextId = 1;

// MARK: API

async function api(path, options = {}) {
  const res = await fetch(path, {
    ...options,
    headers: { "content-type": "application/json", ...(options.headers || {}) },
    credentials: "same-origin",
  });
  const body = await res.json().catch(() => ({}));
  if (!res.ok) throw Object.assign(new Error(body.error || `HTTP ${res.status}`), { status: res.status });
  return body;
}

// MARK: Passkeys (WebAuthn JSON <-> browser objects)

const b64urlToBuf = (s) => {
  const pad = "=".repeat((4 - (s.length % 4)) % 4);
  const bin = atob((s + pad).replace(/-/g, "+").replace(/_/g, "/"));
  return Uint8Array.from(bin, (c) => c.charCodeAt(0)).buffer;
};
const bufToB64url = (buf) =>
  btoa(String.fromCharCode(...new Uint8Array(buf))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

function creationOptions(o) {
  return {
    ...o,
    challenge: b64urlToBuf(o.challenge),
    user: { ...o.user, id: b64urlToBuf(o.user.id) },
    excludeCredentials: (o.excludeCredentials || []).map((c) => ({ ...c, id: b64urlToBuf(c.id) })),
  };
}

function requestOptions(o) {
  return {
    ...o,
    challenge: b64urlToBuf(o.challenge),
    allowCredentials: (o.allowCredentials || []).map((c) => ({ ...c, id: b64urlToBuf(c.id) })),
  };
}

function credentialJSON(cred) {
  const r = cred.response;
  const response = { clientDataJSON: bufToB64url(r.clientDataJSON) };
  if (r.attestationObject) {
    response.attestationObject = bufToB64url(r.attestationObject);
    response.transports = r.getTransports ? r.getTransports() : [];
  } else {
    response.authenticatorData = bufToB64url(r.authenticatorData);
    response.signature = bufToB64url(r.signature);
    if (r.userHandle) response.userHandle = bufToB64url(r.userHandle);
  }
  return {
    id: cred.id,
    rawId: bufToB64url(cred.rawId),
    type: cred.type,
    response,
    clientExtensionResults: cred.getClientExtensionResults(),
    authenticatorAttachment: cred.authenticatorAttachment,
  };
}

async function createPasskey(setupCode) {
  const options = await api("/api/register/options", { method: "POST", body: JSON.stringify({ setupCode }) });
  const cred = await navigator.credentials.create({ publicKey: creationOptions(options) });
  await api("/api/register/verify", { method: "POST", body: JSON.stringify({ setupCode, response: credentialJSON(cred) }) });
}

/** A fresh passkey check for one sensitive command, even when already signed in. */
async function confirmWithPasskey() {
  const options = await api("/api/confirm/options", { method: "POST", body: "{}" });
  const cred = await navigator.credentials.get({ publicKey: requestOptions(options) });
  const { confirm } = await api("/api/confirm/verify", { method: "POST", body: JSON.stringify({ response: credentialJSON(cred) }) });
  return confirm;
}

async function signIn() {
  const options = await api("/api/login/options", { method: "POST", body: "{}" });
  const cred = await navigator.credentials.get({ publicKey: requestOptions(options) });
  await api("/api/login/verify", { method: "POST", body: JSON.stringify({ response: credentialJSON(cred) }) });
}

// MARK: Screens

function showSignIn(hasPasskey) {
  app.innerHTML = hasPasskey
    ? `<header><h1>Mac Remote</h1></header>
       <button class="primary" id="signin">Sign in with passkey</button>
       <p class="fault" id="fault"></p>`
    : `<header><h1>Mac Remote</h1></header>
       <form id="setup">
         <label for="code">Setup code</label>
         <input id="code" name="code" autocomplete="one-time-code" autocapitalize="off" spellcheck="false" required>
         <button class="primary" type="submit">Create passkey</button>
       </form>
       <p class="fault" id="fault"></p>`;

  const fail = (e) => (document.getElementById("fault").textContent = e.name === "NotAllowedError" ? "Cancelled." : e.message);
  if (hasPasskey) {
    document.getElementById("signin").onclick = () => signIn().then(start, fail);
  } else {
    document.getElementById("setup").onsubmit = (ev) => {
      ev.preventDefault();
      createPasskey(document.getElementById("code").value.trim()).then(start, fail);
    };
  }
}

async function start() {
  try {
    const s = await api("/api/session");
    if (!s.loggedIn) return showSignIn(s.hasPasskey);
    render();
    connect();
  } catch (e) {
    app.innerHTML = `<p class="fault">Can't reach the server: ${escapeHTML(e.message)}</p>
      <button class="primary" onclick="location.reload()">Try again</button>`;
  }
}

// MARK: Live connection

function connect() {
  const proto = location.protocol === "https:" ? "wss" : "ws";
  socket = new WebSocket(`${proto}://${location.host}/api/phone`);
  socket.onopen = () => (retry = 0);
  socket.onmessage = (ev) => {
    const msg = JSON.parse(ev.data);
    if (msg.type === "state") {
      online = msg.online;
      lastSeen = msg.at;
      if (msg.state) state = msg.state;
      if (!dragging) render();
    } else if (msg.type === "result") {
      if (connecting && msg.id === connecting.id) { clearTimeout(connecting.timer); connecting = null; render(); }
      if (!msg.ok) setFault(msg.error);
    }
  };
  socket.onclose = async () => {
    socket = null;
    // A closed socket might mean the session ended; check before retrying.
    const s = await api("/api/session").catch(() => null);
    if (s && !s.loggedIn) return showSignIn(s.hasPasskey);
    setTimeout(connect, Math.min(1000 * 2 ** retry++, 15000));
  };
}

document.addEventListener("visibilitychange", () => {
  if (document.visibilityState === "visible" && !socket && state !== undefined) connect();
});

function send(action, value, confirm) {
  if (!socket || socket.readyState !== WebSocket.OPEN) return setFault("Not connected yet.");
  const command = value === undefined ? { action } : { action, value };
  const id = String(nextId++);
  socket.send(JSON.stringify({ type: "command", id, command, ...(confirm ? { confirm } : {}) }));
  return id;
}

function setFault(text) {
  fault = text || "";
  const el = document.getElementById("fault");
  if (el) el.textContent = fault;
  clearTimeout(setFault.timer);
  if (fault) setFault.timer = setTimeout(() => setFault(""), 5000);
}

// MARK: Rendering

const escapeHTML = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const pct = (v) => Math.round(v * 100);

function timeAgo(ms) {
  if (!ms) return "";
  const d = new Date(ms);
  const sameDay = d.toDateString() === new Date().toDateString();
  return sameDay
    ? d.toLocaleTimeString([], { hour: "numeric", minute: "2-digit" })
    : d.toLocaleString([], { weekday: "short", hour: "numeric", minute: "2-digit" });
}

function batteryText(b) {
  if (!b) return "";
  if (b.charging) return `${b.percent}%, charging`;
  if (b.pluggedIn) return `${b.percent}%, plugged in`;
  if (b.minutesLeft) return `${b.percent}%, ${Math.floor(b.minutesLeft / 60)}h ${b.minutesLeft % 60}m left`;
  return `${b.percent}%`;
}

function strip(id, name, icon, value) {
  const known = typeof value === "number";
  const v = known ? value : 0;
  const label = `<span class="label">${icon}<span>${name}</span><span class="value">${known ? pct(v) : "–"}</span></span>`;
  return `<div class="strip" id="${id}" role="slider" tabindex="0" aria-label="${name}"
      aria-valuemin="0" aria-valuemax="100" aria-valuenow="${Math.round(v * 100)}"
      aria-disabled="${!online || !known}">
    ${label}<div class="fill" style="width:${v * 100}%">${label}</div>
  </div>`;
}

/** A wide or square button with only an icon; the label is for screen readers. */
function iconKey(id, label, icon, pressed, extra = "") {
  const p = pressed === undefined ? "" : ` aria-pressed="${pressed === true}"`;
  return `<button class="key icon${extra}" id="${id}" aria-label="${label}"${p}${online ? "" : " disabled"}>${icon}</button>`;
}

function key(id, label, icon, pressed, extra = "") {
  const p = pressed === undefined ? "" : ` aria-pressed="${pressed === true}"`;
  return `<button class="key${extra}${armed === id ? " armed" : ""}" id="${id}"${p}${online ? "" : " disabled"}>${icon}<span>${label}</span></button>`;
}

// MARK: Sound devices

const KIND = { builtIn: "built-in", bluetooth: "bluetooth", usb: "USB", hdmi: "display", airplay: "AirPlay", virtual: "virtual" };

function outputLabel(s) {
  if (connecting && s.output !== connecting.name) return `connecting to ${connecting.name}…`;
  return s.output || "output";
}

/** A tile that opens the list of speakers or microphones. */
function deviceKey(id, kind, label, icon) {
  return `<button class="key${armed === id ? " armed" : ""}" id="${id}" aria-label="${kind}: ${escapeHTML(label)}"
    aria-expanded="${armed === id}"${online ? "" : " disabled"}>${icon}<span>${escapeHTML(label)}</span></button>`;
}

function deviceList(action, s) {
  const list = (action === "output" ? s.outputs : s.inputs) || [];
  const current = action === "output" ? s.outputID : s.inputID;
  const items = list.map((d) => {
    const kind = d.connected ? KIND[d.kind] || "" : "connect";
    return `<li><button class="device" data-device="${action}" data-id="${escapeHTML(d.id)}" data-name="${escapeHTML(d.name)}"
      data-connected="${d.connected}" aria-pressed="${d.id === current}">
      <span>${escapeHTML(d.name)}</span><span class="kind">${kind}</span></button></li>`;
  }).join("");
  return `<ul class="devices" aria-label="${action === "output" ? "Outputs" : "Inputs"}">${items}</ul>`;
}

function render() {
  const s = state || {};
  const status = online
    ? `<span class="online">online</span>`
    : `<span>offline${lastSeen ? `, last seen ${timeAgo(lastSeen)}` : ""}</span>`;

  const wifiChoice = armed === "wifi"
    ? `<div class="choice">Turn Wi-Fi off for
        <button data-wifi="5">5 min</button><button data-wifi="15">15 min</button><button data-wifi="60">1 hour</button>
        <button class="plain" data-cancel>cancel</button></div>`
    : "";
  const sleepChoice = armed === "sleep"
    ? `<div class="choice">It can't be woken from here.
        <button data-sleep>Sleep</button><button class="plain" data-cancel>cancel</button></div>`
    : "";

  if (!document.getElementById("controls")) {
    // The message box sits outside the parts that redraw, so typing survives state updates.
    app.innerHTML = `<div id="controls"></div>${messageSection()}<div id="tail"></div><div id="notice"></div>`;
    wireMessage();
  }

  document.getElementById("controls").innerHTML = `
    <header>
      <h1>MacBook Pro</h1>
      <p class="status">${status}<span>${batteryText(s.battery)}</span></p>
    </header>

    <section class="strips" aria-label="Sliders">
      ${strip("brightness", "brightness", ICON.sun, s.brightness)}
      <div class="strip-row">
        ${strip("volume", "volume", s.muted ? ICON.muted : ICON.speaker, s.volume)}
        ${iconKey("mute", "mute", ICON.muted, s.muted)}
      </div>
      ${strip("keyboardBrightness", "keyboard", ICON.keyboard, s.keyboardBrightness)}
      <div class="media" role="group" aria-label="Media">
        ${iconKey("previous", "back", ICON.prev)}
        ${iconKey("toggle", "play or pause", ICON.playPause)}
        ${iconKey("next", "next", ICON.next)}
      </div>
    </section>

    <section class="keys" aria-label="Settings">
      <div class="row wide" role="group" aria-label="Sound">
        ${deviceKey("output", "output", outputLabel(s), ICON.output)}
        ${deviceKey("input", "input", s.input || "input", ICON.mic)}
      </div>
      ${armed === "output" || armed === "input" ? deviceList(armed, s) : ""}
      <div class="row wide" role="group" aria-label="Connections">
        ${key("wifi", s.wifi && s.wifiNetwork ? `wi-fi, ${escapeHTML(s.wifiNetwork)}` : "wi-fi", ICON.wifi, s.wifi)}
        ${key("bluetooth", "bluetooth", ICON.bluetooth, s.bluetooth)}
      </div>
      ${wifiChoice}
      <div class="row" role="group" aria-label="Display">
        ${key("nightShift", "night shift", ICON.nightShift, s.nightShift)}
        ${key("darkMode", "dark mode", ICON.dark, s.darkMode)}
        ${key("screenSaver", "screen saver", ICON.saver, s.screenSaverRunning)}
        ${key("displayOff", "screen off", ICON.screenOff, s.displayAsleep)}
      </div>
      <div class="row" role="group" aria-label="Power">
        ${key("keepAwake", "keep awake", ICON.awake, s.keepAwake)}
        ${key("lowPowerMode", "low power", ICON.lowPower, s.lowPowerMode)}
        ${key("lock", "lock", ICON.lock)}
        ${key("sleep", "sleep", ICON.moon, undefined, " warn")}
      </div>
      ${sleepChoice}
    </section>`;

  document.getElementById("tail").innerHTML = `
    <p class="fault" id="fault" role="status">${escapeHTML(fault)}</p>

    <footer>
      <details id="shortcuts">
        <summary>Control Center shortcuts</summary>
        <div id="tokens"></div>
      </details>
      <button class="link" id="signout">Sign out</button>
    </footer>`;

  updateMessage();
  updateNotice();
  wire();
}

// MARK: Notifications on the Mac

/** A bar pinned to the bottom of the phone while the Mac has notifications on screen. */
function updateNotice() {
  const box = document.getElementById("notice");
  const apps = online ? (state || {}).notifications || [] : [];
  const label = apps.length > 1 ? `dismiss ${apps.length} notifications`
    : apps.length ? `dismiss ${escapeHTML(apps[0] || "the")} notification` : "";
  if (box.dataset.label === label) return;   // redrawing would replay the slide-in
  box.dataset.label = label;
  box.innerHTML = label
    ? `<button class="key bar" id="dismissNotifications">${ICON.bellOff}<span>${label}</span></button>`
    : "";
  const b = document.getElementById("dismissNotifications");
  if (b) b.onclick = () => {
    send("dismissNotifications");
    state.notifications = [];
    updateNotice();
  };
}

// MARK: Message on the Mac's screen

const MESSAGE_MAX = 280;
let holding = null;     // interval that renews the hold while the button is down
let shownMessage = null; // id of the message whose countdown is running

function messageSection() {
  return `
    <section class="message" aria-label="Message on the Mac">
      <div class="shown" id="onmac" role="group" aria-label="On the Mac's screen" hidden>
        <div class="on-mac">
          <div class="on-mac-text">
            <p id="onmactext"></p>
            <div class="countdown"><div id="onmacleft"></div></div>
          </div>
          <button type="button" class="key icon" id="holdmessage" aria-label="hold message on screen" aria-pressed="false">${ICON.hand}</button>
        </div>
        <button type="button" class="key icon" id="hidemessage" aria-label="hide message">${ICON.close}</button>
      </div>
      <form id="messageform">
        <textarea id="messagetext" name="message" rows="3" maxlength="${MESSAGE_MAX}"
          aria-label="Message for the Mac" placeholder="Message for the Mac"></textarea>
        <button type="submit" class="key icon" id="showmessage" aria-label="show on the Mac">${ICON.arrow}</button>
      </form>
    </section>`;
}

function updateMessage() {
  const text = document.getElementById("messagetext");
  if (!text) return;
  document.getElementById("showmessage").disabled = !online || !text.value.trim();
  const m = online ? (state || {}).message : null;

  // The message the Mac is showing, with the same countdown, until the Mac says it's gone.
  const box = document.getElementById("onmac");
  const left = document.getElementById("onmacleft");
  box.hidden = !m;
  if (!m) { shownMessage = null; return; }
  document.getElementById("onmactext").textContent = m.text;
  box.classList.toggle("held", m.held);
  if (!m.held && m.id !== shownMessage) {
    left.style.animation = "none";
    void left.offsetWidth;          // restart the countdown for a newly shown message
    left.style.animation = "";
  }
  shownMessage = m.held ? null : m.id;
}

function wireMessage() {
  const form = document.getElementById("messageform");
  const text = document.getElementById("messagetext");
  const hold = document.getElementById("holdmessage");

  text.oninput = updateMessage;
  form.onsubmit = (ev) => {
    ev.preventDefault();
    const value = text.value.trim();
    if (!value) return;
    send("message", value);
    text.value = "";
    text.blur();
    updateMessage();
  };
  document.getElementById("hidemessage").onclick = () => send("hideMessage");

  // The message stays up while the button is down. The Mac drops a hold it stops hearing about,
  // so it's renewed every second.
  const start = () => {
    if (holding || hold.disabled) return;
    hold.setAttribute("aria-pressed", "true");
    send("holdMessage", true);
    holding = setInterval(() => send("holdMessage", true), 1000);
  };
  const stop = () => {
    if (!holding) return;
    clearInterval(holding);
    holding = null;
    hold.setAttribute("aria-pressed", "false");
    send("holdMessage", false);
  };
  hold.onpointerdown = (ev) => { ev.preventDefault(); hold.setPointerCapture(ev.pointerId); start(); };
  hold.onpointerup = hold.onpointercancel = hold.onlostpointercapture = stop;
  hold.oncontextmenu = (ev) => ev.preventDefault();
  hold.onkeydown = (ev) => { if ((ev.key === " " || ev.key === "Enter") && !ev.repeat) { ev.preventDefault(); start(); } };
  hold.onkeyup = (ev) => { if (ev.key === " " || ev.key === "Enter") stop(); };
  document.addEventListener("visibilitychange", () => document.hidden && stop());
}

// MARK: Input

const TOGGLES = ["bluetooth", "nightShift", "darkMode", "lowPowerMode", "keepAwake"];
const SCREEN = { screenSaver: "screenSaverRunning", displayOff: "displayAsleep" };

function wire() {
  for (const id of ["brightness", "volume", "keyboardBrightness"]) wireStrip(document.getElementById(id));

  document.querySelectorAll("#controls .key").forEach((el) => {
    el.onclick = () => {
      const id = el.id;
      const s = state || {};
      if (id in SCREEN) {
        // Turning these off brings the desktop back, so that direction asks for the passkey again.
        const field = SCREEN[id];
        const on = !s[field];
        if (on) { s[field] = true; send(id, true); render(); return; }
        confirmWithPasskey().then(
          (confirm) => { s[field] = false; send(id, false, confirm); render(); },
          (e) => setFault(e.name === "NotAllowedError" ? "Cancelled." : e.message));
      } else if (TOGGLES.includes(id)) {
        s[id] = !s[id];
        send(id, s[id]);
        render();
      } else if (id === "mute") {
        s.muted = !s.muted;
        send("mute", s.muted);
        render();
      } else if (id === "wifi") {
        if (s.wifi) { armed = armed === "wifi" ? null : "wifi"; render(); }
        else send("wifiOn");
      } else if (id === "output" || id === "input") {
        armed = armed === id ? null : id;
        render();
      } else if (id === "sleep") {
        armed = armed === "sleep" ? null : "sleep";
        render();
      } else if (["previous", "toggle", "next"].includes(id)) {
        send("media", id);
      } else {
        send(id);
      }
    };
  });

  app.querySelectorAll("[data-wifi]").forEach((b) => (b.onclick = () => {
    armed = null;
    send("wifiOffFor", Number(b.dataset.wifi));
    render();
  }));
  app.querySelectorAll("[data-device]").forEach((b) => (b.onclick = () => {
    const { device, id, name } = b.dataset;
    armed = null;
    const sent = send(device, id);
    if (sent && b.dataset.connected === "false") {
      clearTimeout(connecting?.timer);
      connecting = { id: sent, name, timer: setTimeout(() => { connecting = null; render(); }, 31000) };
    }
    render();
  }));
  app.querySelectorAll("[data-sleep]").forEach((b) => (b.onclick = () => { armed = null; send("sleep"); render(); }));
  app.querySelectorAll("[data-cancel]").forEach((b) => (b.onclick = () => { armed = null; render(); }));

  document.getElementById("signout").onclick = async () => {
    await api("/api/logout", { method: "POST", body: "{}" }).catch(() => {});
    socket?.close();
    location.reload();
  };
  document.getElementById("shortcuts").ontoggle = (ev) => ev.target.open && loadTokens();
}

function wireStrip(el) {
  const action = el.id;
  const fill = el.querySelector(".fill");
  const inner = fill.querySelector(".label");
  const valueEls = el.querySelectorAll(".value");
  inner.style.width = `${el.clientWidth}px`;
  let lastSent = 0;
  let pending = null;

  const show = (v) => {
    fill.style.width = `${v * 100}%`;
    valueEls.forEach((n) => (n.textContent = pct(v)));
    el.setAttribute("aria-valuenow", Math.round(v * 100));
  };
  // Send at most every 80 ms while dragging, and always the final value.
  const push = (v, final) => {
    (state || {})[action] = v;
    const now = Date.now();
    clearTimeout(pending);
    if (final || now - lastSent > 80) { lastSent = now; send(action, v); }
    else pending = setTimeout(() => { lastSent = Date.now(); send(action, v); }, 80);
  };
  const at = (ev) => {
    const r = el.getBoundingClientRect();
    return Math.min(1, Math.max(0, (ev.clientX - r.left) / r.width));
  };

  el.onpointerdown = (ev) => {
    if (el.getAttribute("aria-disabled") === "true") return;
    el.setPointerCapture(ev.pointerId);
    dragging = action;
    const v = at(ev); show(v); push(v);
  };
  el.onpointermove = (ev) => {
    if (dragging !== action) return;
    const v = at(ev); show(v); push(v);
  };
  el.onpointerup = el.onpointercancel = (ev) => {
    if (dragging !== action) return;
    dragging = null;
    push(at(ev), true);
  };
  el.onkeydown = (ev) => {
    const step = { ArrowRight: 0.0625, ArrowUp: 0.0625, ArrowLeft: -0.0625, ArrowDown: -0.0625 }[ev.key];
    if (step === undefined || el.getAttribute("aria-disabled") === "true") return;
    ev.preventDefault();
    const v = Math.min(1, Math.max(0, ((state || {})[action] ?? 0) + step));
    show(v); push(v, true);
  };
}

// MARK: Shortcuts tokens

async function loadTokens() {
  const box = document.getElementById("tokens");
  const list = await api("/api/tokens").catch((e) => (box.textContent = e.message, null));
  if (!list) return;
  box.innerHTML = `
    <ul class="tokens">${list.map((t) => `<li><span>${escapeHTML(t.name)}</span>
      <button class="link" data-revoke="${t.id}" aria-label="Revoke ${escapeHTML(t.name)}">revoke</button></li>`).join("")}</ul>
    <form id="newtoken">
      <label for="tokenname">Name</label>
      <input id="tokenname" name="tokenname" value="iPhone Control Center" maxlength="40">
      <button class="primary" type="submit">Make a token</button>
    </form>
    <div id="newsecret"></div>`;
  box.querySelectorAll("[data-revoke]").forEach((b) => (b.onclick = async () => {
    await api(`/api/tokens/${b.dataset.revoke}`, { method: "DELETE" });
    loadTokens();
  }));
  document.getElementById("newtoken").onsubmit = async (ev) => {
    ev.preventDefault();
    const t = await api("/api/tokens", { method: "POST", body: JSON.stringify({ name: document.getElementById("tokenname").value }) });
    await loadTokens();
    document.getElementById("newsecret").innerHTML = `
      <p class="fine">Shown once. In Shortcuts, add "Get Contents of URL" with:</p>
      <p class="secret">${location.origin}/api/command</p>
      <p class="fine">Method POST, header <code>Authorization</code> = <code>Bearer</code> and this token:</p>
      <p class="secret">${escapeHTML(t.token)}</p>
      <p class="fine">Request body JSON, for example <code>{"action":"lock"}</code>, <code>{"action":"darkMode","value":"toggle"}</code>, <code>{"action":"displayOff","value":true}</code> or <code>{"action":"volume","delta":0.1}</code>.</p>`;
  };
}

start();
