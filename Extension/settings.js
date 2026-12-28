import { ask, chip, clock, make, send } from "./shared.js";
import { makeScene } from "./scene.js";
import { addDays, drawInsights, duration, isKept, limitProgress, setUpInsights, startOfDay, streak, usage } from "./insights.js";
import { drawSession, setUpSession, tickSession } from "./session.js";
import { drawGatekeeper, setUpGatekeeper } from "./gatekeeper.js";
import { allApps, drawPlaces, placeFrom, setUpPlaces } from "./places.js";

const find = (selector) => document.querySelector(selector);
const field = (name) => find(`[name="${name}"]`);
const isPopup = chrome.extension.getViews({ type: "popup" }).includes(window);
document.body.classList.toggle("popup", isPopup);
const scene = makeScene("dawn", find(".banner"), "banner");
let state, revision, locked = [], catalog = [], status, editing, connection;

/// Runs an action and says so when it fails.
async function attempt(work) {
  try {
    await work();
    find("#problem").hidden = true;
  } catch (error) {
    find("#problem").textContent = error.message;
    find("#problem").hidden = false;
  }
}

async function load() {
  ({ connection } = await chrome.storage.local.get("connection"));
  if (!connection) return welcome();
  find("main").hidden = false;
  find("nav").hidden = isPopup;
  await attempt(async () => {
    if (!catalog.length) catalog = await send("catalog");
    ({ state, locked, revision } = await send("state"));
    status = (await ask("status")).status;
    find("#old").hidden = status.ideas !== undefined && catalog[0]?.sites !== undefined;
    draw();
    if (!isPopup) drawLog(await send("log?last=100"));
  });
}

/// Other devices change things too.
async function followOthers() {
  if (document.hidden || !state) return;
  const latest = await send("state").catch(() => null);
  if (latest && latest.revision !== revision) await load();
}

/// One area at a time, named in the address. In the small window everything it shows fits below each other.
function showArea() {
  const name = document.getElementById(location.hash.slice(1))?.classList.contains("area") ? location.hash.slice(1) : "today";
  for (const area of document.querySelectorAll(".area")) area.hidden = !isPopup && area.id !== name;
  for (const link of document.querySelectorAll("nav a")) { if (link.hash === `#${name}`) link.ariaCurrent = "page"; else link.ariaCurrent = null; }
}

/// The first steps, or only the one about the server.
function welcome(step = "") {
  if (!isPopup) return location.assign(`welcome.html${step}`);
  chrome.tabs.create({ url: `welcome.html${step}` });
  close();
}

async function save(change) {
  await attempt(async () => {
    if (change) await send("sync", { changes: [change] });
    await load();
  });
}

// MARK: Drawing

function draw() {
  drawServices();
  drawToday();
  drawInsights(state);
  drawGatekeeper(state);
  drawSession(state);
  drawPlaces(state, status, catalog);
  for (const name of switches) field(name).checked = Boolean(state.video[name]);
  shortest.value = state.video.shortestSeconds == null ? null : state.video.shortestSeconds / 60;
  longest.value = state.video.longestMinutes ?? null;
  field("extraTimeNeedsGatekeeper").checked = Boolean(state.extraTimeNeedsGatekeeper);
  find("#ideas").replaceChildren(...(state.ideas ?? []).map((idea) => make("button", { type: "button", className: "idea", ariaLabel: `Remove ${idea}`, onclick: () => save({ ideas: state.ideas.filter((entry) => entry !== idea) }) }, idea)));
  field("pauseSeconds").value = state.pauseSeconds;
  find("#rules").replaceChildren(...state.rules.map((rule) => make("li", {},
    make("div", {}, rule.name || names(rule), make("small", {}, rule.name ? `${names(rule)}, ${describe(rule)}` : describe(rule))),
    locked.includes(rule.id)
      ? make("span", { className: "muted", title: "A rule that is closing something right now can't be changed." }, "Locked while active")
      : make("button", { onclick: () => edit(rule) }, "Edit"))));
  if (!state.rules.length) find("#rules").append(make("li", {}, "No rules yet. Add one to guard your first site."));
  chrome.extension.isAllowedIncognitoAccess((allowed) => { find("#incognito").hidden = allowed; });
}

const names = (rule) => rule.apps.map((app) => app.name).join(", ");

function drawToday() {
  const now = new Date(), used = limitProgress(state, now), count = streak(state, now);
  find("#today-total").textContent = duration(usage(state, startOfDay(now), addDays(now, 1), now));
  find("#today-share").textContent = used == null ? "in guarded sites and apps today" : `${Math.floor(used * 100)}% of today's limits`;
  find("#streak").textContent = `${count}-day streak`;
  find("#streak-days").replaceChildren(...Array.from({ length: 7 }, (_, index) => {
    const day = addDays(now, index - 6), isBefore = day < startOfDay(new Date((state.firstUse + 978307200) * 1000)), kept = !isBefore && isKept(state, day);
    return make("li", { className: kept ? "kept" : "" }, make("span", { className: "unseen" }, `${day.toLocaleDateString(undefined, { weekday: "long" })}: ${kept ? "kept" : isBefore ? "before Limit" : "not kept"}`), make("span", { ariaHidden: "true" }, day.toLocaleDateString(undefined, { weekday: "narrow" })));
  }));
}

/// The banner shows how things stand: night while something is closed, day while something is open, dawn otherwise.
function drawBanner() {
  const is = (access) => status.services.some((service) => service.access === access), isTimed = status.services.some((service) => service.access === "open" && service.until > Date.now());
  scene.time = is("closed") ? "night" : isTimed ? "day" : "dawn";
  scene.rise(isTimed ? 1 : 0.4);
  document.body.classList.toggle("on-light", !is("closed"));
}

function drawServices() {
  drawBanner();
  find("#services").replaceChildren(...status.services.map((service) => {
    const left = service.until && service.until - Date.now();
    const text = service.access === "closed" ? "Closed" : service.access === "pause" ? "Pause first" : left ? `Open, ${clock(left)}` : "Open";
    return make("li", {}, make("div", {}, service.name, service.minutesLeft == null ? null : make("small", {}, `${service.minutesLeft} min left today`)),
      make("div", {}, make("span", { className: `state ${service.access}` }, text),
        left ? make("button", { className: "plain", onclick: () => attempt(async () => { await send("leave", { service: service.id }); await load(); }) }, "Close now") : null));
  }));
}

function drawLog(entries) {
  find("#log").replaceChildren(...entries.map((entry) => make("li", {}, make("div", {}, entry.text, make("small", {}, entry.device)),
    make("time", { dateTime: entry.date }, new Date(entry.date).toLocaleString(undefined, { weekday: "short", hour: "2-digit", minute: "2-digit" })))));
}

const time = (minutes) => `${String(Math.floor(minutes / 60) % 24).padStart(2, "0")}:${String(minutes % 60).padStart(2, "0")}`;
const dayNames = [2, 3, 4, 5, 6, 7, 1].map((day) => [day, new Date(2023, 0, day).toLocaleDateString(undefined, { weekday: "short" })]);

function describe({ kind, days }) {
  const what = kind.limit ? `${kind.limit.minutes} min a day${kind.limit.shared ? ", shared" : ""}` : kind.schedule ? `Closed ${time(kind.schedule.start)} to ${time(kind.schedule.end)}` : "Pause before opening";
  return days.length === 7 ? what : `${what}, ${dayNames.filter(([day]) => days.includes(day)).map(([, name]) => name).join(" ")}`;
}

// MARK: Rule editor

/// Sites and apps typed into the open rule. Kept once the rule is.
let fresh = [];

function edit(rule) {
  editing = rule;
  fresh = [];
  const form = find("#rule"), chosen = new Set(rule?.apps.map((app) => app.id)), kind = rule ? Object.keys(rule.kind)[0] : "pause";
  form.reset();
  form.elements.kind.value = kind;
  form.elements.title.value = rule?.name ?? "";
  if (rule?.kind.limit) { form.elements.minutes.value = rule.kind.limit.minutes; form.elements.shared.checked = rule.kind.limit.shared; }
  if (rule?.kind.schedule) { form.elements.start.value = time(rule.kind.schedule.start); form.elements.end.value = time(rule.kind.schedule.end); }
  const all = allApps(catalog, state), known = [...all, ...(rule?.apps ?? []).filter((app) => !all.some((entry) => entry.id === app.id))];
  find("#apps").replaceChildren(...known.map((app) => chip("app", app.id, app.name, chosen.has(app.id))));
  find("#days").replaceChildren(...dayNames.map(([day, name]) => chip("day", day, name, rule ? rule.days.includes(day) : true)));
  find("#delete").hidden = !rule;
  form.hidden = false;
  find("#add").hidden = true;
  showKind();
  form.scrollIntoView({ block: "nearest" });
}

function showKind() {
  const kind = find("#rule").elements.kind.value;
  for (const name of ["limit", "schedule"]) {
    find(`#${name}`).hidden = kind !== name;
    // Hidden fields must not stop the form from being sent.
    find(`#${name}`).querySelectorAll("input").forEach((input) => { input.disabled = kind !== name; });
  }
}

function closeEditor() {
  find("#rule").hidden = true;
  find("#add").hidden = false;
}

/// Something Limit doesn't know yet.
const other = field("other"), addOther = () => attempt(async () => {
  const place = placeFrom(other.value, catalog, [...state.additions ?? [], ...fresh]);
  if (!place) return;
  fresh.push(place);
  find("#apps").append(chip("app", place.id, place.name, true));
  other.value = "";
});
find("#other button").onclick = addOther;
other.onkeydown = (event) => { if (event.key === "Enter") { event.preventDefault(); addOther(); } };

find("#add").onclick = () => edit();
find("#cancel").onclick = closeEditor;
find("#delete").onclick = () => { closeEditor(); save({ rules: { removed: [editing.id] } }); };
find("#rule").onchange = showKind;
find("#rule").onsubmit = (event) => {
  event.preventDefault();
  const { elements } = event.target, checked = (name) => [...event.target.querySelectorAll(`[name="${name}"]:checked`)].map((input) => input.value);
  const minutes = (value) => { const [hour, minute] = value.split(":").map(Number); return hour * 60 + minute; };
  const apps = checked("app").map((id) => editing?.apps.find((app) => app.id === id) ?? allApps(catalog, { additions: [...state.additions ?? [], ...fresh] }).find((app) => app.id === id)), days = checked("day").map(Number);
  attempt(async () => {
    // Typed, but "Add" not pressed.
    if (other.value.trim()) throw new Error(`Add “${other.value.trim()}” first, or clear the field.`);
    if (!apps.length) throw new Error("Choose at least one site.");
    if (!days.length) throw new Error("Choose at least one day.");
    const kind = {
      pause: () => ({ pause: {} }),
      limit: () => ({ limit: { minutes: Number(elements.minutes.value), shared: elements.shared.checked } }),
      schedule: () => ({ schedule: { start: minutes(elements.start.value), end: minutes(elements.end.value) } }),
    }[elements.kind.value]();
    if (kind.schedule && (kind.schedule.end - kind.schedule.start + 1440) % 1440 < 15) throw new Error("Closed hours need at least 15 minutes.");
    closeEditor();
    const places = fresh.filter((place) => apps.some((app) => app.id === place.id));
    await save({ ...(places.length && { additions: { saved: places } }), rules: { saved: [{ id: editing?.id ?? crypto.randomUUID(), name: elements.title.value.trim(), kind, apps, days }] } });
  });
};

// MARK: Settings

const switches = ["hidesShorts", "onlySubscriptions", "hidesWhatDoesNotFit"];
for (const name of switches) field(name).onchange = ({ target }) => save({ video: { ...state.video, [name]: target.checked } });
field("extraTimeNeedsGatekeeper").onchange = ({ target }) => save({ extraTimeNeedsGatekeeper: target.checked });

/// A few common lengths, and a field for any other. Counts minutes, `null` is any length.
function lengthField(id, minutes, none, changed) {
  const select = make("select", { id }, make("option", { value: "" }, none), ...minutes.map((value) => make("option", { value }, value === 60 ? "1 hour" : `${value} min`)), make("option", { value: "own" }, "Other…"));
  const input = make("input", { type: "number", min: 0.5, max: 600, step: 0.5, ariaLabel: "Minutes" }), own = make("span", { hidden: true }, input, "min");
  select.onchange = () => {
    own.hidden = select.value !== "own";
    if (own.hidden) changed(select.value ? Number(select.value) : null); else { input.value = ""; input.focus(); }
  };
  input.onchange = () => { if (input.value && input.reportValidity()) changed(Number(input.value)); };
  find(`#${id}-field`).append(own, select);
  return {
    set value(value) {
      const isOwn = value != null && !minutes.includes(value);
      // Not while the user is about to type one.
      if (value == null && document.activeElement === input) return;
      select.value = isOwn ? "own" : value ?? "";
      own.hidden = !isOwn;
      if (isOwn) input.value = value;
    },
  };
}

const saveLengths = (lengths) => attempt(async () => {
  const video = { ...state.video, ...lengths };
  if (video.shortestSeconds && video.longestMinutes && video.shortestSeconds >= video.longestMinutes * 60) {
    draw();
    throw new Error("The shortest length has to be below the longest, or no video would be left.");
  }
  await save({ video });
});
const shortest = lengthField("shortest", [1, 2, 3, 5, 10], "Any length", (minutes) => saveLengths({ shortestSeconds: minutes == null ? undefined : Math.round(minutes * 60) }));
const longest = lengthField("longest", [10, 20, 30, 45, 60, 90], "Any length", (minutes) => saveLengths({ longestMinutes: minutes == null ? undefined : Math.max(1, Math.round(minutes)) }));

find("#idea").onsubmit = (event) => {
  event.preventDefault();
  const { idea } = event.target.elements, text = idea.value.trim();
  if (text && !state.ideas?.includes(text)) save({ ideas: [...(state.ideas ?? []), text] });
  idea.value = "";
};
field("pauseSeconds").onchange = ({ target }) => save({ pauseSeconds: Number(target.value) });

find("#emergency-open").onclick = () => { find("#emergency").hidden = false; find("#emergency-open").hidden = true; };
find("#emergency-close").onclick = () => { find("#emergency").hidden = true; find("#emergency-open").hidden = false; };
for (const choice of document.querySelectorAll("#emergency [data-minutes]")) choice.onclick = () => attempt(async () => {
  await send("emergency", { minutes: Number(choice.dataset.minutes) });
  find("#emergency-close").click();
  await load();
});

setUpInsights();
setUpSession(save);
setUpGatekeeper(save, attempt);
setUpPlaces(save, attempt);

let invitation;
find("#invite").onclick = () => attempt(async () => {
  const { code, seconds } = await send("invite", {}), ends = Date.now() + seconds * 1000, box = find("#invitation");
  const isLocal = /\/\/(127\.|localhost|\[::1\])/.test(connection.server);
  box.querySelector("b").textContent = `${code.slice(0, 3)} ${code.slice(3)}`;
  box.hidden = false;
  clearInterval(invitation);
  const tick = () => {
    const isOver = ends <= Date.now();
    box.querySelector("p").textContent = isOver ? "This code has expired."
      : `Enter it on the new device with the address ${connection.server}. Works for ${clock(ends - Date.now())}.${isLocal ? " This address only works on this computer." : ""}`;
    if (isOver) clearInterval(invitation);
  };
  tick();
  invitation = setInterval(tick, 1000);
});
find("#change").onclick = () => welcome("#server");
find("#open").onclick = () => chrome.runtime.openOptionsPage();
onhashchange = () => { showArea(); scrollTo(0, 0); };
showArea();
setInterval(() => { if (status) { drawServices(); tickSession(); } }, 1000);
setInterval(followOthers, 5000);
load();
