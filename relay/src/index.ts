import { DurableObject } from "cloudflare:workers";
import {
  generateAuthenticationOptions,
  generateRegistrationOptions,
  verifyAuthenticationResponse,
  verifyRegistrationResponse,
  type AuthenticatorTransportFuture,
} from "@simplewebauthn/server";
import { isoBase64URL } from "@simplewebauthn/server/helpers";
import { needsPasskey, resolveCommand, type State } from "./commands";

export interface Env {
  MAC: DurableObjectNamespace<MacRoom>;
  MAC_TOKEN: string; // the Mac's own token, set with `wrangler secret put MAC_TOKEN`
  SETUP_CODE: string; // needed to register a passkey, set with `wrangler secret put SETUP_CODE`
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    // One Mac, so one Durable Object holds everything.
    return env.MAC.get(env.MAC.idFromName("mac")).fetch(request);
  },
} satisfies ExportedHandler<Env>;

// A passkey works only on the site it was made for (rpID is that site's hostname).
type Credential = { id: string; rpID: string; publicKey: string; counter: number; transports?: AuthenticatorTransportFuture[] };
type ShortcutToken = { id: string; name: string; hash: string; created: number };
type Pending = { resolve: (r: { ok: boolean; error?: string }) => void; timer: ReturnType<typeof setTimeout> };

const SESSION_COOKIE = "__Host-mr_session";
const SESSION_DAYS = 30;
const COMMAND_TIMEOUT_MS = 6000;
const CONNECT_TIMEOUT_MS = 30_000; // switching to a Bluetooth output waits for it to connect
const MAC_STALE_MS = 60_000; // the Mac pings every 20 s
const CONFIRM_MS = 60_000; // a passkey confirmation is good for one command within this time

const json = (body: unknown, status = 200, headers: HeadersInit = {}) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json", ...headers } });

const randomToken = (bytes = 32) => isoBase64URL.fromBuffer(crypto.getRandomValues(new Uint8Array(bytes)));

async function sha256(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return isoBase64URL.fromBuffer(new Uint8Array(digest));
}

async function sameSecret(a: string, b: string): Promise<boolean> {
  const [ha, hb] = await Promise.all([sha256(a), sha256(b)]);
  return crypto.subtle.timingSafeEqual(new TextEncoder().encode(ha), new TextEncoder().encode(hb));
}

function cookie(request: Request, name: string): string | null {
  for (const part of (request.headers.get("cookie") ?? "").split(";")) {
    const [k, ...v] = part.trim().split("=");
    if (k === name) return v.join("=");
  }
  return null;
}

function bearer(request: Request): string | null {
  const h = request.headers.get("authorization") ?? "";
  return h.startsWith("Bearer ") ? h.slice(7).trim() : null;
}

export class MacRoom extends DurableObject<Env> {
  pending = new Map<string, Pending>();

  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    // Answer the Mac's keepalive pings without waking the object.
    ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair('{"type":"ping"}', '{"type":"pong"}'));
  }

  async fetch(request: Request): Promise<Response> {
    const url = new URL(request.url);
    const route = `${request.method} ${url.pathname}`;
    try {
      // The Mac's own connection.
      if (route === "GET /api/mac") return await this.connectMac(request);

      // Anything else that changes something must come from this site (cookies are SameSite=Strict too).
      if (request.method !== "GET" && !bearer(request)) {
        const origin = request.headers.get("origin");
        if (origin !== url.origin) return json({ error: "bad origin" }, 403);
      }

      switch (route) {
        case "GET /api/session":
          return json({ loggedIn: await this.hasSession(request), hasPasskey: (await this.credentials(request)).length > 0 });
        case "POST /api/register/options":
          return await this.registerOptions(request);
        case "POST /api/register/verify":
          return await this.registerVerify(request);
        case "POST /api/login/options":
          return await this.assertionOptions(request, "login");
        case "POST /api/login/verify":
          return await this.loginVerify(request);
        case "POST /api/logout":
          return await this.logout(request);
      }

      // Everything below needs a signed-in phone, or a Shortcuts token where noted.
      const viaSession = await this.hasSession(request);
      const viaToken = !viaSession && (await this.hasShortcutToken(request));
      if (!viaSession && !viaToken) return json({ error: "not signed in" }, 401);

      switch (route) {
        case "GET /api/state":
          return json(await this.snapshot());
        case "POST /api/command":
          return await this.commandOverHttp(request);
      }
      if (!viaSession) return json({ error: "not allowed with a shortcut token" }, 403);

      switch (route) {
        case "GET /api/phone":
          return await this.connectPhone(request);
        case "GET /api/tokens":
          return json((await this.tokens()).map(({ hash, ...t }) => t));
        case "POST /api/tokens":
          return await this.createToken(request);
        case "POST /api/confirm/options":
          return await this.assertionOptions(request, "confirm");
        case "POST /api/confirm/verify":
          return await this.confirmVerify(request);
      }
      if (request.method === "DELETE" && url.pathname.startsWith("/api/tokens/")) {
        const id = url.pathname.slice("/api/tokens/".length);
        await this.ctx.storage.put("tokens", (await this.tokens()).filter((t) => t.id !== id));
        return json({ ok: true });
      }
      return json({ error: "not found" }, 404);
    } catch (e) {
      return json({ error: e instanceof Error ? e.message : String(e) }, 400);
    }
  }

  // MARK: Passkeys

  async allCredentials(): Promise<Credential[]> {
    return (await this.ctx.storage.get<Credential[]>("credentials")) ?? [];
  }

  /** Passkeys made for the site this request came to. */
  async credentials(request: Request): Promise<Credential[]> {
    const { rpID } = this.rp(request);
    return (await this.allCredentials()).filter((c) => c.rpID === rpID);
  }

  rp(request: Request) {
    const url = new URL(request.url);
    return { rpID: url.hostname, origin: url.origin };
  }

  async registerOptions(request: Request): Promise<Response> {
    const { setupCode } = (await request.json()) as { setupCode?: string };
    // A new passkey needs the setup code, and once one exists, also a signed-in session.
    if (!setupCode || !(await sameSecret(setupCode, this.env.SETUP_CODE))) return json({ error: "wrong setup code" }, 403);
    const creds = await this.credentials(request);
    if (creds.length > 0 && !(await this.hasSession(request))) return json({ error: "sign in first" }, 403);

    const options = await generateRegistrationOptions({
      rpName: "Mac Remote",
      rpID: this.rp(request).rpID,
      userName: "owner",
      userDisplayName: "Mac Remote",
      attestationType: "none",
      excludeCredentials: creds.map((c) => ({ id: c.id, transports: c.transports })),
      authenticatorSelection: { residentKey: "required", userVerification: "required" },
    });
    await this.ctx.storage.put("challenge:register", { challenge: options.challenge, expires: Date.now() + 5 * 60_000 });
    return json(options);
  }

  async registerVerify(request: Request): Promise<Response> {
    const body = (await request.json()) as { response: any; setupCode?: string };
    if (!body.setupCode || !(await sameSecret(body.setupCode, this.env.SETUP_CODE))) return json({ error: "wrong setup code" }, 403);
    const challenge = await this.takeChallenge("register");
    const { rpID, origin } = this.rp(request);
    const result = await verifyRegistrationResponse({
      response: body.response,
      expectedChallenge: challenge,
      expectedOrigin: origin,
      expectedRPID: rpID,
      requireUserVerification: true,
    });
    if (!result.verified || !result.registrationInfo) return json({ error: "passkey not verified" }, 400);
    const c = result.registrationInfo.credential;
    // A saved passkey with no site can't sign in anywhere, so it's dropped here.
    const all = (await this.allCredentials()).filter((k) => k.rpID);
    all.push({ id: c.id, rpID, publicKey: isoBase64URL.fromBuffer(c.publicKey), counter: c.counter, transports: c.transports });
    await this.ctx.storage.put("credentials", all);
    return this.startSession();
  }

  /** Options for a passkey check: "login" starts a session, "confirm" approves one sensitive command. */
  async assertionOptions(request: Request, kind: "login" | "confirm"): Promise<Response> {
    const creds = await this.credentials(request);
    const options = await generateAuthenticationOptions({
      rpID: this.rp(request).rpID,
      allowCredentials: creds.map((c) => ({ id: c.id, transports: c.transports })),
      userVerification: "required",
    });
    await this.ctx.storage.put(`challenge:${kind}`, { challenge: options.challenge, expires: Date.now() + 5 * 60_000 });
    return json(options);
  }

  async loginVerify(request: Request): Promise<Response> {
    const failure = await this.verifyAssertion(request, "login");
    return failure ?? this.startSession();
  }

  /** A fresh passkey check, even when already signed in. Returns a one-time code for the next command. */
  async confirmVerify(request: Request): Promise<Response> {
    const failure = await this.verifyAssertion(request, "confirm");
    if (failure) return failure;
    const code = randomToken();
    await this.ctx.storage.put(`confirm:${await sha256(code)}`, { expires: Date.now() + CONFIRM_MS });
    return json({ confirm: code });
  }

  async takeConfirmation(code: unknown): Promise<boolean> {
    if (typeof code !== "string" || !code) return false;
    const key = `confirm:${await sha256(code)}`;
    const c = await this.ctx.storage.get<{ expires: number }>(key);
    await this.ctx.storage.delete(key);
    return !!c && c.expires >= Date.now();
  }

  /** Checks a passkey assertion. Returns an error response, or null when it's good. */
  async verifyAssertion(request: Request, kind: "login" | "confirm"): Promise<Response | null> {
    const { response } = (await request.json()) as { response: any };
    const challenge = await this.takeChallenge(kind);
    const { rpID, origin } = this.rp(request);
    const creds = await this.allCredentials();
    const cred = creds.find((c) => c.id === response?.id && c.rpID === rpID);
    if (!cred) return json({ error: "unknown passkey" }, 403);
    const result = await verifyAuthenticationResponse({
      response,
      expectedChallenge: challenge,
      expectedOrigin: origin,
      expectedRPID: rpID,
      credential: { id: cred.id, publicKey: isoBase64URL.toBuffer(cred.publicKey), counter: cred.counter, transports: cred.transports },
      requireUserVerification: true,
    });
    if (!result.verified) return json({ error: "passkey not verified" }, 403);
    cred.counter = result.authenticationInfo.newCounter;
    await this.ctx.storage.put("credentials", creds);
    return null;
  }

  async takeChallenge(kind: string): Promise<string> {
    const key = `challenge:${kind}`;
    const c = await this.ctx.storage.get<{ challenge: string; expires: number }>(key);
    await this.ctx.storage.delete(key);
    if (!c || c.expires < Date.now()) throw new Error("challenge expired, try again");
    return c.challenge;
  }

  // MARK: Sessions and Shortcuts tokens

  async startSession(): Promise<Response> {
    const token = randomToken();
    await this.ctx.storage.put(`session:${await sha256(token)}`, { expires: Date.now() + SESSION_DAYS * 86_400_000 });
    return json({ ok: true }, 200, {
      "set-cookie": `${SESSION_COOKIE}=${token}; Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age=${SESSION_DAYS * 86_400}`,
    });
  }

  async hasSession(request: Request): Promise<boolean> {
    const token = cookie(request, SESSION_COOKIE);
    if (!token) return false;
    const key = `session:${await sha256(token)}`;
    const s = await this.ctx.storage.get<{ expires: number }>(key);
    if (!s) return false;
    if (s.expires < Date.now()) {
      await this.ctx.storage.delete(key);
      return false;
    }
    return true;
  }

  async logout(request: Request): Promise<Response> {
    const token = cookie(request, SESSION_COOKIE);
    if (token) await this.ctx.storage.delete(`session:${await sha256(token)}`);
    return json({ ok: true }, 200, { "set-cookie": `${SESSION_COOKIE}=; Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age=0` });
  }

  async tokens(): Promise<ShortcutToken[]> {
    return (await this.ctx.storage.get<ShortcutToken[]>("tokens")) ?? [];
  }

  async hasShortcutToken(request: Request): Promise<boolean> {
    const token = bearer(request);
    if (!token) return false;
    const hash = await sha256(token);
    return (await this.tokens()).some((t) => t.hash === hash);
  }

  async createToken(request: Request): Promise<Response> {
    const { name } = (await request.json()) as { name?: string };
    const token = randomToken();
    const entry: ShortcutToken = { id: randomToken(8), name: (name || "Shortcuts").slice(0, 40), hash: await sha256(token), created: Date.now() };
    await this.ctx.storage.put("tokens", [...(await this.tokens()), entry]);
    // The plain token is only ever shown here, once.
    return json({ id: entry.id, name: entry.name, created: entry.created, token });
  }

  // MARK: Mac and phone connections

  macSocket(): WebSocket | null {
    const open = this.ctx.getWebSockets("mac").filter((ws) => !(ws.deserializeAttachment() as { closed?: boolean } | null)?.closed);
    return open[0] ?? null;
  }

  markClosed(ws: WebSocket) {
    ws.serializeAttachment({ closed: true });
  }

  macOnline(): boolean {
    const ws = this.macSocket();
    if (!ws) return false;
    const lastPing = this.ctx.getWebSocketAutoResponseTimestamp(ws)?.getTime() ?? 0;
    const lastMessage = (ws.deserializeAttachment() as { lastMessage?: number } | null)?.lastMessage ?? 0;
    return Date.now() - Math.max(lastPing, lastMessage) < MAC_STALE_MS;
  }

  async snapshot() {
    const saved = await this.ctx.storage.get<{ state: State; at: number }>("state");
    return { online: this.macOnline(), state: saved?.state ?? null, at: saved?.at ?? null };
  }

  async connectMac(request: Request): Promise<Response> {
    const token = bearer(request);
    if (!token || !(await sameSecret(token, this.env.MAC_TOKEN))) return json({ error: "bad Mac token" }, 401);
    if (request.headers.get("upgrade") !== "websocket") return json({ error: "expected a WebSocket" }, 426);
    for (const old of this.ctx.getWebSockets("mac")) {
      this.markClosed(old);
      try { old.close(4000, "replaced by a new connection"); } catch {}
    }
    const [client, server] = Object.values(new WebSocketPair());
    this.ctx.acceptWebSocket(server, ["mac"]);
    server.serializeAttachment({ lastMessage: Date.now() });
    return new Response(null, { status: 101, webSocket: client });
  }

  async connectPhone(request: Request): Promise<Response> {
    if (request.headers.get("upgrade") !== "websocket") return json({ error: "expected a WebSocket" }, 426);
    const origin = request.headers.get("origin");
    if (origin !== new URL(request.url).origin) return json({ error: "bad origin" }, 403);
    const [client, server] = Object.values(new WebSocketPair());
    this.ctx.acceptWebSocket(server, ["phone"]);
    server.send(JSON.stringify({ type: "state", ...(await this.snapshot()) }));
    return new Response(null, { status: 101, webSocket: client });
  }

  async broadcast() {
    const msg = JSON.stringify({ type: "state", ...(await this.snapshot()) });
    for (const ws of this.ctx.getWebSockets("phone")) {
      try { ws.send(msg); } catch {}
    }
  }

  /** Sends a checked command to the Mac and waits for its answer. */
  async sendToMac(input: unknown, confirmation?: unknown): Promise<{ ok: boolean; error?: string }> {
    const saved = await this.ctx.storage.get<{ state: State }>("state");
    const command = resolveCommand(input, saved?.state ?? null);
    if (needsPasskey(command) && !(await this.takeConfirmation(confirmation)))
      return { ok: false, error: "waking the screen needs your passkey" };
    const mac = this.macSocket();
    if (!mac || !this.macOnline()) return { ok: false, error: "Mac is offline" };
    const id = randomToken(9);
    const result = new Promise<{ ok: boolean; error?: string }>((resolve) => {
      const timer = setTimeout(() => {
        this.pending.delete(id);
        resolve({ ok: false, error: "Mac didn't answer" });
      }, command.action === "output" ? CONNECT_TIMEOUT_MS : COMMAND_TIMEOUT_MS);
      this.pending.set(id, { resolve, timer });
    });
    mac.send(JSON.stringify({ type: "command", id, command }));
    return result;
  }

  async commandOverHttp(request: Request): Promise<Response> {
    const body = (await request.json()) as { confirm?: unknown };
    const result = await this.sendToMac(body, body?.confirm);
    return json(result, result.ok ? 200 : 502);
  }

  async webSocketMessage(ws: WebSocket, raw: string | ArrayBuffer) {
    const tags = this.ctx.getTags(ws);
    let msg: any;
    try { msg = JSON.parse(typeof raw === "string" ? raw : new TextDecoder().decode(raw)); } catch { return; }

    if (tags.includes("mac")) {
      ws.serializeAttachment({ lastMessage: Date.now() });
      if (msg.type === "state" && typeof msg.state === "object") {
        await this.ctx.storage.put("state", { state: msg.state, at: Date.now() });
        await this.broadcast();
      } else if (msg.type === "result" && typeof msg.id === "string") {
        const p = this.pending.get(msg.id);
        if (p) {
          clearTimeout(p.timer);
          this.pending.delete(msg.id);
          p.resolve({ ok: !!msg.ok, error: msg.error });
        }
      } else if (msg.type === "sleeping") {
        this.markClosed(ws);
        ws.close(1000, "Mac is going to sleep");
        await this.broadcast();
      }
      return;
    }

    if (tags.includes("phone") && msg.type === "command") {
      let result: { ok: boolean; error?: string };
      try {
        result = await this.sendToMac(msg.command, msg.confirm);
      } catch (e) {
        result = { ok: false, error: e instanceof Error ? e.message : String(e) };
      }
      try { ws.send(JSON.stringify({ type: "result", id: msg.id, ...result })); } catch {}
    }
  }

  async webSocketClose(ws: WebSocket, code: number) {
    if (this.ctx.getTags(ws).includes("mac")) {
      this.markClosed(ws);
      await this.broadcast();
    }
    try { ws.close(code, "closed"); } catch {}
  }

  async webSocketError(ws: WebSocket) {
    if (this.ctx.getTags(ws).includes("mac")) {
      this.markClosed(ws);
      await this.broadcast();
    }
  }
}
