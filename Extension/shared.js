export async function ask(type, details = {}) {
  const { value, error, offline } = await chrome.runtime.sendMessage({ type, ...details });
  if (error) throw Object.assign(new Error(error), { offline });
  return value;
}

export const send = (path, body) => ask("request", { path, body });

/// Builds an element: `make("button", { className: "primary", onclick }, "Text", child)`.
export function make(tag, properties = {}, ...children) {
  const element = Object.assign(document.createElement(tag), properties);
  element.append(...children.filter((child) => child != null));
  return element;
}

export function clock(milliseconds) {
  const seconds = Math.max(0, Math.ceil(milliseconds / 1000)), two = (number) => String(number).padStart(2, "0");
  return seconds >= 3600 ? `${Math.floor(seconds / 3600)}:${two(Math.floor(seconds / 60) % 60)}:${two(seconds % 60)}` : `${Math.floor(seconds / 60)}:${two(seconds % 60)}`;
}

/// One answer to tap in a `.chips` group.
export const chip = (name, value, label, checked, type = "checkbox") => make("label", {}, make("input", { type, name, value, checked }), make("span", {}, label));

/// Completes what people type, by the same rule as `SyncClient.address`: https for names on the internet, http for the own network.
export function serverAddress(typed) {
  const text = typed.trim(), host = text.split("/")[0];
  const isNear = host.includes(":") || !host.includes(".") || host.endsWith(".local") || /^[\d.]+$/.test(host);
  const url = new URL(text.includes("://") ? text : `${isNear ? "http" : "https"}://${text}`);
  // Chrome keeps a space in a name as %20.
  if (!/^https?:$/.test(url.protocol) || url.hostname.includes("%")) throw new TypeError("Not a web address");
  return url.origin;
}
