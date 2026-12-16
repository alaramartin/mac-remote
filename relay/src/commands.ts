// The fixed list of commands the Mac accepts. Anything else is rejected here and again on the Mac.

export type State = Record<string, unknown>;
export type Command = { action: string; value?: number | boolean | string };

type Kind = "fraction" | "bool" | "minutes" | "none" | "media" | "text" | "device";

const ACTIONS: Record<string, Kind> = {
  volume: "fraction",
  brightness: "fraction",
  keyboardBrightness: "fraction",
  mute: "bool",
  nightShift: "bool",
  darkMode: "bool",
  bluetooth: "bool",
  lowPowerMode: "bool",
  keepAwake: "bool",
  wifiOffFor: "minutes",
  wifiOn: "none",
  lock: "none",
  displayOff: "bool",
  screenSaver: "bool",
  sleep: "none",
  media: "media",
  message: "text",
  hideMessage: "none",
  holdMessage: "bool",
  output: "device",
  input: "device",
  dismissNotifications: "none",
};

// State field that holds each toggle's current value, for "toggle" requests.
const STATE_KEY: Record<string, string> = { mute: "muted", displayOff: "displayAsleep", screenSaver: "screenSaverRunning" };

const MEDIA = ["play", "pause", "toggle", "next", "previous"];
export const MESSAGE_MAX = 280;

/** Waking the screen brings the desktop back, so it needs a fresh passkey check on the phone. */
export function needsPasskey(c: Command): boolean {
  return (c.action === "displayOff" || c.action === "screenSaver") && c.value === false;
}

/**
 * Checks a request and turns "toggle" and relative steps (delta) into plain values using the last known state.
 * Shortcuts send these so a single Control Center button can flip a setting or nudge the volume.
 */
export function resolveCommand(input: unknown, state: State | null): Command {
  if (typeof input !== "object" || input === null) throw new Error("command must be an object");
  const { action, value, delta } = input as { action?: unknown; value?: unknown; delta?: unknown };
  if (typeof action !== "string" || !(action in ACTIONS)) throw new Error(`unknown action ${String(action)}`);
  const kind = ACTIONS[action];
  const current = state?.[STATE_KEY[action] ?? action];

  switch (kind) {
    case "fraction": {
      let v = value;
      if (typeof delta === "number") {
        if (typeof current !== "number") throw new Error(`current ${action} unknown`);
        v = current + delta;
      }
      if (typeof v !== "number" || !Number.isFinite(v)) throw new Error(`${action} needs a number from 0 to 1`);
      return { action, value: Math.min(1, Math.max(0, v)) };
    }
    case "bool": {
      if (value === "toggle") {
        if (typeof current !== "boolean") throw new Error(`current ${action} unknown`);
        return { action, value: !current };
      }
      if (typeof value !== "boolean") throw new Error(`${action} needs true, false or "toggle"`);
      return { action, value };
    }
    case "minutes": {
      if (typeof value !== "number" || !Number.isInteger(value) || value < 1 || value > 240)
        throw new Error(`${action} needs whole minutes from 1 to 240`);
      return { action, value };
    }
    case "media": {
      if (typeof value !== "string" || !MEDIA.includes(value)) throw new Error(`media needs one of ${MEDIA.join(", ")}`);
      return { action, value };
    }
    case "text": {
      const text = typeof value === "string" ? value.trim() : "";
      if (!text || text.length > MESSAGE_MAX) throw new Error(`${action} needs text of 1 to ${MESSAGE_MAX} characters`);
      return { action, value: text };
    }
    case "device": {
      if (typeof value !== "string" || !value || value.length > 200) throw new Error(`${action} needs a device id`);
      return { action, value };
    }
    case "none":
      return { action };
  }
}
