// End-to-end check against `wrangler dev`: registers a passkey with a software authenticator,
// signs in, makes a Shortcuts token, and drives the Mac over HTTP and the phone WebSocket.
// Usage: node test/e2e.mjs [base url] [setup code]
import crypto from "node:crypto";
import WebSocket from "ws";

const BASE = process.argv[2] || "http://localhost:8787";
const SETUP = process.argv[3] || "dev-setup-code";
const origin = new URL(BASE).origin;
const rpID = new URL(BASE).hostname;
const b64u = (b) => Buffer.from(b).toString("base64url");
const sha = (b) => crypto.createHash("sha256").update(b).digest();

// Minimal CBOR encoder: maps, ints, byte strings, text.
function cbor(v) {
  const head = (major, n) => {
    if (n < 24) return Buffer.from([(major << 5) | n]);
    if (n < 256) return Buffer.from([(major << 5) | 24, n]);
    const b = Buffer.alloc(3); b[0] = (major << 5) | 25; b.writeUInt16BE(n, 1); return b;
  };
  if (typeof v === "number") return v >= 0 ? head(0, v) : head(1, -1 - v);
  if (typeof v === "string") { const s = Buffer.from(v); return Buffer.concat([head(3, s.length), s]); }
  if (Buffer.isBuffer(v)) return Buffer.concat([head(2, v.length), v]);
  if (v instanceof Map) return Buffer.concat([head(5, v.size), ...[...v].flatMap(([k, x]) => [cbor(k), cbor(x)])]);
  throw new Error("cbor: unsupported");
}

const { privateKey, publicKey } = crypto.generateKeyPairSync("ec", { namedCurve: "P-256" });
const jwk = publicKey.export({ format: "jwk" });
const credId = crypto.randomBytes(16);
let signCount = 0;

let cookie = "";
async function call(path, { method = "GET", body, headers = {} } = {}) {
  const res = await fetch(BASE + path, {
    method,
    headers: { "content-type": "application/json", origin, ...(cookie ? { cookie } : {}), ...headers },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const set = res.headers.get("set-cookie");
  if (set) cookie = set.split(";")[0];
  const json = await res.json().catch(() => ({}));
  return { status: res.status, json };
}

function check(label, cond, extra = "") {
  console.log(`${cond ? "PASS" : "FAIL"}  ${label}${extra ? `  (${extra})` : ""}`);
  if (!cond) process.exitCode = 1;
}

// Register
let r = await call("/api/session");
check("session before sign-in", r.json.loggedIn === false, JSON.stringify(r.json));

r = await call("/api/register/options", { method: "POST", body: { setupCode: "wrong" } });
check("wrong setup code refused", r.status === 403);

r = await call("/api/register/options", { method: "POST", body: { setupCode: SETUP } });
check("registration options", r.status === 200 && r.json.challenge, r.json.error);
const cose = cbor(new Map([[1, 2], [3, -7], [-1, 1], [-2, Buffer.from(jwk.x, "base64url")], [-3, Buffer.from(jwk.y, "base64url")]]));
const credLen = Buffer.alloc(2); credLen.writeUInt16BE(credId.length);
const regAuthData = Buffer.concat([sha(rpID), Buffer.from([0x45]), Buffer.alloc(4), Buffer.alloc(16), credLen, credId, cose]);
const regClient = Buffer.from(JSON.stringify({ type: "webauthn.create", challenge: r.json.challenge, origin, crossOrigin: false }));
r = await call("/api/register/verify", {
  method: "POST",
  body: {
    setupCode: SETUP,
    response: {
      id: b64u(credId), rawId: b64u(credId), type: "public-key", clientExtensionResults: {},
      response: {
        clientDataJSON: b64u(regClient),
        attestationObject: b64u(cbor(new Map([["fmt", "none"], ["attStmt", new Map()], ["authData", regAuthData]]))),
        transports: ["internal"],
      },
    },
  },
});
check("passkey registered", r.status === 200, r.json.error);

// Sign in again with a fresh session
cookie = "";
r = await call("/api/register/options", { method: "POST", body: { setupCode: SETUP } });
check("second passkey needs sign-in", r.status === 403);
// Signs a passkey assertion for /api/login/* or /api/confirm/*.
async function usePasskey(kind) {
  const o = await call(`/api/${kind}/options`, { method: "POST", body: {} });
  if (o.status !== 200) return o;
  const count = Buffer.alloc(4); count.writeUInt32BE(++signCount);
  const authData = Buffer.concat([sha(rpID), Buffer.from([0x05]), count]);
  const client = Buffer.from(JSON.stringify({ type: "webauthn.get", challenge: o.json.challenge, origin, crossOrigin: false }));
  const signature = crypto.sign("sha256", Buffer.concat([authData, sha(client)]), privateKey);
  return call(`/api/${kind}/verify`, {
    method: "POST",
    body: {
      response: {
        id: b64u(credId), rawId: b64u(credId), type: "public-key", clientExtensionResults: {},
        response: { clientDataJSON: b64u(client), authenticatorData: b64u(authData), signature: b64u(signature) },
      },
    },
  });
}

const signedOutCookie = cookie;
r = await usePasskey("confirm");
check("passkey confirmation needs a session", r.status === 401);
cookie = signedOutCookie;
r = await usePasskey("login");
check("signed in with passkey", r.status === 200, r.json.error);
r = await call("/api/session");
check("session after sign-in", r.json.loggedIn === true);

// Origin check
r = await call("/api/tokens", { method: "POST", body: {}, headers: { origin: "https://evil.example" } });
check("other origin refused", r.status === 403);

// Shortcuts token
r = await call("/api/tokens", { method: "POST", body: { name: "test" } });
check("token made", r.status === 200 && r.json.token);
const token = r.json.token;
const saved = cookie; cookie = "";
const auth = { authorization: `Bearer ${token}` };
r = await call("/api/state", { headers: auth });
check("state with token", r.status === 200, JSON.stringify(r.json).slice(0, 120));
r = await call("/api/tokens", { headers: auth });
check("token can't manage tokens", r.status === 403);
r = await call("/api/command", { method: "POST", body: { action: "rm -rf" }, headers: auth });
check("unknown action refused", r.status === 400, `${r.status} ${JSON.stringify(r.json)}`);

r = await call("/api/command", { method: "POST", body: { action: "displayOff", value: false }, headers: auth });
check("waking the screen without a passkey refused", r.status === 502 && /passkey/.test(r.json.error), JSON.stringify(r.json));
cookie = saved;
r = await usePasskey("confirm");
cookie = "";
check("passkey confirmation", r.status === 200 && r.json.confirm, r.json.error);
const confirmCode = r.json.confirm;

const online = (await call("/api/state", { headers: auth })).json.online;
console.log(`Mac online: ${online}`);
if (online) {
  const before = (await call("/api/state", { headers: auth })).json.state.brightness;
  r = await call("/api/command", { method: "POST", body: { action: "brightness", value: 0.5 }, headers: auth });
  check("brightness over HTTP", r.status === 200 && r.json.ok, r.json.error);
  await new Promise((res) => setTimeout(res, 1500));
  let st = (await call("/api/state", { headers: auth })).json.state;
  check("state shows new brightness", Math.abs(st.brightness - 0.5) < 0.01, String(st.brightness));
  const nightShiftBefore = st.nightShift;
  r = await call("/api/command", { method: "POST", body: { action: "nightShift", value: "toggle" }, headers: auth });
  check("toggle night shift", r.json.ok, r.json.error);
  r = await call("/api/command", { method: "POST", body: { action: "nightShift", value: nightShiftBefore }, headers: auth });
  await new Promise((res) => setTimeout(res, 1200));

  // Phone WebSocket
  cookie = saved;
  const ws = new WebSocket(BASE.replace(/^http/, "ws") + "/api/phone", { headers: { cookie, origin } });
  const msgs = [];
  ws.on("message", (d) => msgs.push(JSON.parse(d)));
  await new Promise((res, rej) => { ws.on("open", res); ws.on("error", rej); });
  await new Promise((res) => setTimeout(res, 500));
  check("phone gets state on connect", msgs[0]?.type === "state" && msgs[0].online === true);
  ws.send(JSON.stringify({ type: "command", id: "1", command: { action: "brightness", value: before } }));
  await new Promise((res) => setTimeout(res, 1500));
  check("phone command result", msgs.some((m) => m.type === "result" && m.id === "1" && m.ok));
  check("phone gets live state push", msgs.some((m) => m.type === "state" && Math.abs(m.state.brightness - before) < 0.01));
  // The screen is already on, so waking it again changes nothing on the Mac.
  ws.send(JSON.stringify({ type: "command", id: "2", command: { action: "displayOff", value: false }, confirm: confirmCode }));
  await new Promise((res) => setTimeout(res, 1500));
  check("wake with passkey confirmation", msgs.some((m) => m.type === "result" && m.id === "2" && m.ok), JSON.stringify(msgs.find((m) => m.id === "2")));
  ws.send(JSON.stringify({ type: "command", id: "3", command: { action: "displayOff", value: false }, confirm: confirmCode }));
  await new Promise((res) => setTimeout(res, 800));
  check("confirmation works only once", msgs.some((m) => m.type === "result" && m.id === "3" && !m.ok));
  ws.close();
}
