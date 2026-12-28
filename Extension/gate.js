import { ask, clock, make, send } from "./shared.js";
import { serviceFor } from "./sites.js";

const main = document.querySelector("main");
const id = new URLSearchParams(location.search).get("service");
const target = location.hash.slice(1);
let service, status, showing;

const show = (...content) => main.replaceChildren(...content);

/// Only back to the site this screen stands in front of, never to an address someone put in the link.
function proceed() {
  location.replace(serviceFor(target, [service]) ? target : `https://${service.sites[0]}/`);
}

function leave() {
  if (history.length > 2) history.go(-1); else chrome.tabs.getCurrent((tab) => chrome.tabs.remove(tab.id));
}

async function load() {
  const { status: latest, offline } = await ask("status");
  status = latest;
  service = status?.services.find((entry) => entry.id === id);
  if (!service) return show(message("Nothing is guarding this site.", "The rule for it was removed.", make("button", { className: "primary", onclick: () => location.replace(target) }, "Open it")));
  document.title = `${service.name} · Limit`;
  if (service.access === "open" && (!service.until || service.until > Date.now())) return proceed();
  if (offline) {
    showing = null;
    return show(message("Limit can't be reached.", `${service.name} stays closed until your server answers.`, make("button", { className: "primary", onclick: load }, "Try again")));
  }
  if (service.access === showing) return;
  showing = service.access;
  if (service.access === "closed") checkIn(); else breathe();
}

function message(title, text, ...actions) {
  return make("div", { className: "breath" }, make("h1", {}, title), make("p", { className: "muted" }, text), make("div", { className: "choices" }, ...actions, make("button", { onclick: leave }, "Leave")));
}

// MARK: Pause

function breathe() {
  const sun = make("div", { className: "sun" }), title = make("h1", {}, "Breathe in"), count = make("p", { className: "count muted" });
  const choices = make("div", { className: "choices" });
  title.setAttribute("aria-live", "polite");
  show(make("div", { className: "breath" }, make("div", { className: "sky", ariaHidden: "true" }, sun), title, count, choices, make("button", { className: "plain", onclick: leave }, "I can wait")));

  // Four seconds in, six out. Time only passes while this page is in front.
  let elapsed = 0, last = performance.now();
  sun.style.transitionDuration = "4s";
  requestAnimationFrame(() => requestAnimationFrame(() => sun.classList.add("in")));
  const timer = setInterval(() => {
    const now = performance.now();
    if (!document.hidden) elapsed += Math.min(now - last, 1000) / 1000;
    last = now;
    const phase = elapsed % 10, isIn = phase < 4;
    if (elapsed >= status.pauseSeconds) {
      clearInterval(timer);
      return choose(title, count, choices);
    }
    sun.style.transitionDuration = isIn ? "4s" : "6s";
    sun.classList.toggle("in", isIn);
    if (title.textContent !== (isIn ? "Breathe in" : "Breathe out")) title.textContent = isIn ? "Breathe in" : "Breathe out";
    count.textContent = Math.ceil(status.pauseSeconds - elapsed);
  }, 100);
}

function choose(title, count, choices) {
  title.textContent = `Still want ${service.name}?`;
  const left = service.minutesLeft ?? Infinity;
  count.textContent = left < Infinity ? `${left} min left today. For how long?` : "For how long?";
  const lengths = [5, 10, 20, 30, 45, 60].filter((minutes) => minutes <= left);
  if (!lengths.length) lengths.push(Math.max(1, left));
  choices.replaceChildren(...lengths.map((minutes) => make("button", {
    onclick: async () => {
      try {
        await send("visit", { service: id, minutes });
        proceed();
      } catch (error) {
        count.textContent = error.message;
        showing = null;
        load();
      }
    },
  }, `${minutes} min`)));
}

// MARK: Check-in

function checkIn() {
  const messages = [], talk = make("div", { className: "talk" });
  talk.setAttribute("aria-live", "polite");
  const input = make("textarea", { rows: 1, maxLength: 500, placeholder: `Reply to ${status.gatekeeper}`, ariaLabel: `Reply to ${status.gatekeeper}` });
  const submit = make("button", { className: "primary" }, "Send");
  const form = make("form", {}, input, submit);
  const emergency = make("section", { className: "emergency", hidden: true },
    make("h2", {}, "Real emergency?"), make("p", {}, "Opens everything on all your devices. No questions, but it ends your streak."),
    make("div", { className: "choices" }, ...[[30, "30 min"], [60, "1 hour"], [1440, "24 hours"]].map(([minutes, label]) =>
      make("button", { onclick: async () => { await send("emergency", { minutes }); proceed(); } }, label))));

  show(make("div", { className: "checkin" },
    make("header", {}, make("div", {}, make("h1", {}, `${service.name} is closed`), make("p", { className: "muted" }, reasonText())), make("button", { onclick: leave }, "Leave")),
    talk, form, make("button", { className: "plain", type: "button", onclick: () => { emergency.hidden = !emergency.hidden; } }, "Emergency Pass"), emergency));

  const add = (role, text) => { const line = make("p", { className: role }, text); talk.append(line); line.scrollIntoView({ block: "end" }); return line; };
  add("assistant", "What do you need?");
  if (service.holdUntil > Date.now()) hold(talk, form, service.holdUntil); else input.focus();

  input.onkeydown = (event) => { if (event.key === "Enter" && !event.shiftKey && !event.isComposing) { event.preventDefault(); form.requestSubmit(); } };
  form.onsubmit = async (event) => {
    event.preventDefault();
    const text = input.value.trim();
    if (!text || submit.disabled) return;
    input.value = "";
    talk.querySelectorAll(".ticket, .error").forEach((element) => element.remove());
    add("user", text);
    messages.push({ role: "user", text });
    submit.disabled = true;
    const thinking = add("assistant", "…");
    try {
      const answer = await send("checkin", { service: id, messages });
      thinking.textContent = answer.reply;
      messages.push({ role: "assistant", text: answer.reply });
      if (answer.decision === "pass") pass(talk, answer.minutes);
      if (answer.decision === "hold") hold(talk, form, answer.status.services.find((entry) => entry.id === id)?.holdUntil);
    } catch (error) {
      thinking.className = "error";
      thinking.textContent = error.message;
      messages.pop();
      input.value = text;
    }
    submit.disabled = false;
    input.focus();
  };
}

function reasonText() {
  const reason = service.reason ?? "";
  if (reason.includes("focus session")) return "A focus session is running. Tell your Gatekeeper if you need it anyway.";
  if (reason.includes("limit")) return "Today's limit is used up. Tell your Gatekeeper if you need more.";
  return "Your schedule keeps it closed at this hour. Tell your Gatekeeper if you need it anyway.";
}

function pass(talk, minutes) {
  const start = make("button", {
    onclick: async () => {
      start.disabled = true;
      try { await send("pass", { service: id }); proceed(); } catch (error) { talk.append(make("p", { className: "error" }, error.message)); }
    },
  }, "Start");
  talk.append(make("div", { className: "ticket" }, make("div", {}, make("small", {}, "Pass"), make("b", {}, `${minutes} min`)), start));
  start.scrollIntoView({ block: "end" });
}

function hold(talk, form, until) {
  const time = make("b", {}, clock(until - Date.now()));
  const ticket = make("div", { className: "ticket hold" }, make("div", {}, make("small", {}, "Hold: not right now"), time), make("button", { onclick: leave }, "Done"));
  talk.append(ticket);
  form.hidden = true;
  const timer = setInterval(() => {
    time.textContent = clock(until - Date.now());
    if (until > Date.now()) return;
    clearInterval(timer);
    ticket.remove();
    form.hidden = false;
  }, 500);
}

// Another device may have opened it in the meantime.
chrome.storage.onChanged.addListener(({ status: change }) => {
  const latest = change?.newValue?.services.find((entry) => entry.id === id);
  if (service && latest?.access === "open" && latest.until > Date.now()) { service = latest; proceed(); }
});
load();
