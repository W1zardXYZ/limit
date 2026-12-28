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
