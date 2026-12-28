// What counts as a site or app: the addresses Limit knows, and those the user added.

import { make } from "./shared.js";
import { serviceFor, siteFrom } from "./sites.js";

const open = new Set();
let list, state, status, catalog, save, attempt;

export function setUpPlaces(saves, attempts) {
  list = document.querySelector("#places");
  [save, attempt] = [saves, attempts];
}

const added = (id) => state.additions?.find((entry) => entry.id === id);
const knownAs = (id) => catalog.find((entry) => entry.id === id);

/// Everything a rule can be about, with the user's own at the end.
export const allApps = (catalog, state) => [...catalog, ...(state.additions ?? []).filter((entry) => !catalog.some((app) => app.id === entry.id))].map(({ id, name, urlScheme }) => ({ id, name, urlScheme }));

/// Something new from what was typed: an address, or the name of an app on the Mac.
export function placeFrom(typed, catalog, others) {
  const text = typed.trim(), site = siteFrom(text);
  if (!text) return null;
  const same = site && serviceFor(`https://${site}`, [...catalog, ...others].filter((entry) => entry.sites));
  if (same) throw new Error(`That already belongs to ${same.name}.`);
  if (!site && /[./]/.test(text)) throw new Error("That address isn't valid.");
  return { id: `custom-${crypto.randomUUID()}`, name: (site ?? text).slice(0, 40), sites: site ? [site] : [], macApps: site ? [] : [text] };
}

export function drawPlaces(latest, now, known) {
  [state, status, catalog] = [latest, now, known];
  // Not under someone's fingers.
  if (list.querySelector("input:focus")?.value) return;
  const guarded = state.rules.flatMap((rule) => rule.apps), ids = [...new Set([...guarded, ...(state.additions ?? [])].map((entry) => entry.id))];
  list.replaceChildren(...ids.map((id) => place(id, added(id)?.name ?? guarded.find((app) => app.id === id)?.name ?? id, guarded.some((app) => app.id === id))));
  if (!ids.length) list.append(make("p", { className: "muted" }, "Add a rule first."));
}

function place(id, name, isGuarded) {
  const known = knownAs(id), own = added(id) ?? { id, name, sites: [], macApps: [] }, sites = [...known?.sites ?? [], ...own.sites];
  const isClosed = status.services.some((service) => service.id === id && service.access === "closed"), count = sites.length;
  const change = (next) => save({ additions: { saved: [{ ...own, name: known?.name ?? name, ...next }] } });
  const chip = (text, remove) => (remove && !isClosed ? make("button", { type: "button", className: "idea", ariaLabel: `Remove ${text}`, onclick: remove }, text) : make("span", {}, text));
  const field = (placeholder, label, add) => {
    const input = make("input", { maxLength: 200, placeholder, ariaLabel: `${label} for ${name}`, autocomplete: "off", spellcheck: false, required: true });
    return make("form", { className: "inline", onsubmit: (event) => {
      event.preventDefault();
      const text = input.value.trim();
      if (text) attempt(async () => { await add(text); input.value = ""; input.blur(); });
    } }, input, make("button", {}, "Add"));
  };
  const details = make("details", { open: open.has(id), ontoggle: ({ target }) => { if (target.open) open.add(id); else open.delete(id); } },
    make("summary", {}, make("b", {}, name), make("small", {}, count ? `${count} ${count === 1 ? "address" : "addresses"}` : "No address")),
    make("h3", {}, "Addresses"),
    make("div", { className: "chips" }, ...(known?.sites ?? []).map((site) => chip(site)), ...own.sites.map((site) => chip(site, () => change({ sites: own.sites.filter((entry) => entry !== site) })))),
    field("example.com/videos", "Address", async (text) => {
      const site = siteFrom(text);
      if (!site) throw new Error("That address isn't valid.");
      if (!sites.includes(site)) await change({ sites: [...own.sites, site] });
    }),
    make("h3", {}, "Apps on the Mac"),
    known?.macApps?.length || own.macApps.length ? make("div", { className: "chips" }, known?.macApps?.length ? chip(name) : null, ...own.macApps.map((app) => chip(app, () => change({ macApps: own.macApps.filter((entry) => entry !== app) })))) : null,
    field("Its name, such as Steam", "App", async (text) => { if (!own.macApps.includes(text)) await change({ macApps: [...own.macApps, text] }); }),
    isClosed ? make("p", { className: "muted" }, "It's closed right now. You can add something, but not take anything away.") : null,
    known || isGuarded ? null : make("button", { type: "button", className: "plain", onclick: () => save({ additions: { removed: [id] } }) }, `Delete ${name}`));
  return details;
}
