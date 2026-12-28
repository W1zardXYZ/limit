import { ask, chip, make, send, serverAddress } from "./shared.js";
import { makeScene } from "./scene.js";

const main = document.querySelector("main"), scene = makeScene("dawn", document.body, "near");
main.className = "welcome";
const suggestions = ["Go for a walk", "Read a few pages", "Stretch", "Make a coffee", "Call someone", "Tidy one thing", "Play an instrument"];
const chosen = { sites: new Set(), ideas: new Set(), pauseSeconds: 10, video: { hidesShorts: true, hidesWhatDoesNotFit: true, onlySubscriptions: false } };
let catalog = [], server = "http://127.0.0.1:8430", step = 0;

const button = (label, onclick, className = "primary") => make("button", { type: "button", className, onclick }, label);
const checked = (container) => [...container.querySelectorAll("input:checked")].map((input) => input.value);

/// One question per screen. The sun is a little higher on each.
function show(title, text, ...panel) {
  const list = steps(), light = step === list.length - 1 ? 1 : 0.25 + (step / list.length) * 0.7;
  scene.time = step < 2 ? "dawn" : "day";
  scene.rise(light);
  const heading = make("h1", { tabIndex: -1 }, title), order = (children) => children.filter(Boolean).map((child, index) => { child.style.setProperty("--order", index); return child; });
  heading.style.outline = "none";
  main.replaceChildren(
    make("div", { className: "top" },
      make("div", { className: "steps", role: "img", ariaLabel: `Step ${step + 1} of ${list.length}` }, ...list.map((_, index) => make("i", { className: index === step ? "now" : "" }))),
      make("header", { className: "enter" }, ...order([heading, text && make("p", {}, text)]))),
    make("form", { className: "panel enter", onsubmit: (event) => event.preventDefault() }, ...order(panel)));
  heading.focus({ preventScroll: true });
}

function complain(error) {
  main.querySelector(".error")?.remove();
  const note = make("p", { className: "error", role: "alert" }, error.message);
  main.querySelector(".panel").append(note);
  note.scrollIntoView({ block: "nearest" });
}

const steps = () => [hello, connect, sites, ...(chosen.sites.has("youtube") ? [youtube] : []), breath, ideas, done];
const go = (change) => { step += change; steps()[step](); };
const back = () => button("Back", () => go(-1), "plain");

// MARK: Steps

function hello() {
  show("Welcome to Limit", "A breath before the sites that eat your day, and a kind word when it's time to stop.", button("Get started", () => go(1)));
}

async function connect() {
  const address = make("input", { inputMode: "url", spellcheck: false, name: "server", value: server, required: true, autocomplete: "off" });
  const code = make("input", { className: "code", name: "code", required: true, autocomplete: "off", spellcheck: false, placeholder: "123 456", ariaLabel: "Code" });
  const name = make("input", { name: "name", value: browserName(), maxLength: 40, required: true, autocomplete: "off" });
  const where = make("label", { className: "field" }, "Address of your server", address), next = button("Connect", join);
  show("Connect your server", "It keeps your rules the same on every device.", where,
    make("label", { className: "field" }, "Code", code), make("label", { className: "field" }, "What to call this browser", name), next,
    make("details", {}, make("summary", {}, "Where do I find the code?"), make("p", {}, "On a browser or phone that's already connected, choose “Add a device”. If this is your first one, the server shows the code when it starts.")), back());

  async function join() {
    if (next.disabled) return;
    next.disabled = true;
    try {
      const origin = serverAddress(address.value);
      await ask("connect", { server: origin, key: code.value.trim(), name: name.value.trim() });
      server = origin;
      await afterConnecting();
    } catch (error) {
      complain(error instanceof TypeError ? new Error("That address isn't valid.") : error);
      next.disabled = false;
    }
  }
  main.querySelector("form").onsubmit = (event) => { event.preventDefault(); join(); };
  code.oninput = () => { if (/^\d{3}\s?\d{3}$/.test(code.value.trim()) && (address.validity.valid)) join(); };

  // Usually it runs right here, then the address is nobody's business.
  if (await ask("find", { server }) && where.isConnected && address.value === server) {
    const note = main.querySelector("header p"), before = note.textContent;
    where.hidden = true;
    note.textContent = "Found it on this computer. Now the code it gave you.";
    const other = button("It's on another computer", () => { where.hidden = false; other.remove(); note.textContent = before; address.value = ""; address.focus(); }, "plain");
    next.after(other);
    code.focus();
  }
}

/// Browsers built on Chrome mostly call themselves Chrome, so the name can be changed.
function browserName() {
  const brand = navigator.userAgentData?.brands.map((entry) => entry.brand).find((entry) => !/not|chromium/i.test(entry)) ?? (/Safari/.test(navigator.userAgent) && !/Chrom/.test(navigator.userAgent) ? "Safari" : "Browser");
  return `${brand.replace("Google ", "")} on ${/Mac/.test(navigator.platform) ? "Mac" : /Win/.test(navigator.platform) ? "Windows" : /iPhone|iPad/.test(navigator.userAgent) ? "iPhone" : "this computer"}`;
}

async function afterConnecting() {
  catalog = await send("catalog");
  const { state } = await send("state");
  if (!state.rules.length) return go(1);
  // Set up on another device already.
  step = steps().length - 1;
  done("You're connected.", "Your rules from your other devices work here now.");
}

function sites() {
  const list = make("div", { className: "chips" }, ...catalog.map((app) => chip("site", app.id, app.name, chosen.sites.has(app.id))));
  const next = button("Continue", () => go(1));
  list.onchange = () => { chosen.sites = new Set(checked(list)); next.disabled = !chosen.sites.size; };
  next.disabled = !chosen.sites.size;
  show("Which ones pull you in?", "You'll take a breath before opening them.", list, next, back());
}

const toggle = (label, name) => make("label", { className: "switch" }, make("span", {}, label),
  make("input", { type: "checkbox", role: "switch", name, checked: chosen.video[name], onchange: ({ target }) => { chosen.video[name] = target.checked; } }));

function youtube() {
  show("A calmer YouTube", "You can change this any time.",
    toggle("Hide Shorts", "hidesShorts"), toggle("Hide videos longer than the time I have", "hidesWhatDoesNotFit"), toggle("Only show channels I follow", "onlySubscriptions"),
    button("Continue", () => go(1)), back());
}

function breath() {
  const list = make("div", { className: "chips", role: "radiogroup" }, ...[[5, "5 seconds"], [10, "10 seconds"], [20, "20 seconds"], [30, "30 seconds"]].map(([seconds, label]) => chip("pause", seconds, label, chosen.pauseSeconds === seconds, "radio")));
  list.onchange = () => { chosen.pauseSeconds = Number(checked(list)[0]); };
  show("How long a breath?", "Long enough to notice, short enough to not annoy you.", list, button("Continue", () => go(1)), back());
}

function ideas() {
  const list = make("div", { className: "chips" }), input = make("input", { maxLength: 40, placeholder: "Something of yours", ariaLabel: "Something of yours", autocomplete: "off" });
  const draw = () => list.replaceChildren(...[...new Set([...suggestions, ...chosen.ideas])].map((idea) => chip("idea", idea, idea, chosen.ideas.has(idea))));
  const add = () => { if (input.value.trim()) chosen.ideas.add(input.value.trim()); input.value = ""; draw(); };
  list.onchange = () => { chosen.ideas = new Set(checked(list)); };
  draw();
  const own = make("div", { className: "row" }, input, button("Add", add, ""));
  input.onkeydown = (event) => { if (event.key === "Enter") { event.preventDefault(); add(); } };
  show("What would you rather do?", "Limit reminds you of it when your time is up.", list, own, button("Finish", finish), back());
}

async function finish({ target }) {
  target.disabled = true;
  try {
    const { state } = await send("state");
    const apps = catalog.filter((app) => chosen.sites.has(app.id)).map(({ id, name, urlScheme }) => ({ id, name, urlScheme }));
    await send("sync", { changes: [{
      rules: { saved: [{ id: crypto.randomUUID(), name: "", kind: { pause: {} }, apps, days: [1, 2, 3, 4, 5, 6, 7] }] },
      pauseSeconds: chosen.pauseSeconds, ideas: [...chosen.ideas], video: { ...state.video, ...chosen.video },
    }] });
    go(1);
  } catch (error) {
    complain(error);
    target.disabled = false;
  }
}

async function done(title = "You're all set.", text = "Open one of your sites and take the first breath.") {
  // Safari has no such switch, and no page for it.
  const canAsk = chrome.extension.isAllowedIncognitoAccess && !/Safari/.test(browserName());
  const isPrivateCovered = !canAsk || await chrome.extension.isAllowedIncognitoAccess();
  show(title, text, isPrivateCovered ? null : make("p", {}, "One gap left: private windows. Turn on “Allow in Incognito” to close it."),
    isPrivateCovered ? null : button("Show me the switch", () => chrome.tabs.create({ url: `chrome://extensions/?id=${chrome.runtime.id}` }), ""),
    button("See all settings", () => location.replace("settings.html")));
}

const { connection } = await chrome.storage.local.get("connection");
if (connection) server = connection.server;
if (location.hash === "#server") go(1); else hello();
